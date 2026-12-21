"""仅依据 Google 响应授予权益，本模块不保存凭据。

购买属于 Play 账号，各设备通过 BillingClient 恢复，不共享 Apple 权益。
购买令牌是敏感凭据，不写日志、不导出、不返回其他客户端。
"""
from datetime import datetime, timezone
import hashlib
import json

PACKAGE = 'org.bitlap.assets'
PRODUCTS = {'iassets_pro_monthly', 'iassets_pro_yearly', 'iassets_pro_lifetime'}


class VerificationError(Exception):
    """故意不包含令牌、上游响应或其他隐私内容。"""


def validate_integrity(verdict, payload, certificates, now):
    request = verdict.get('requestDetails', {})
    app = verdict.get('appIntegrity', {})
    expected = hashlib.sha256(payload.encode()).hexdigest()
    timestamp = int(request.get('timestampMillis', 0)) / 1000
    if (request.get('requestPackageName') != PACKAGE
            or request.get('requestHash') != expected
            or not -30 <= now.timestamp() - timestamp <= 120
            or app.get('appRecognitionVerdict') != 'PLAY_RECOGNIZED'
            or app.get('packageName') != PACKAGE
            or not set(app.get('certificateSha256Digest', [])) & certificates
            or verdict.get('accountDetails', {}).get('appLicensingVerdict') != 'LICENSED'):
        raise VerificationError()
    # 标准令牌由 Google 防止重放；复用后的空结果及调试／侧载结果均拒绝。


def purchases_from_payload(payload):
    try:
        rows = json.loads(payload)['purchases']
        if not isinstance(rows, list) or not 1 <= len(rows) <= 20:
            raise VerificationError()
        result = {}
        for row in rows:
            product, token = row['productId'], row['purchaseToken']
            if product not in PRODUCTS or not isinstance(token, str) or not 1 <= len(token) <= 4096:
                raise VerificationError()
            if token in result and result[token] != product:
                raise VerificationError()
            result[token] = product
        return [(product, token) for token, product in result.items()]
    except (KeyError, TypeError, ValueError) as error:
        raise VerificationError() from error


def verify_entitlements(rows, publisher, now=None):
    """读取 Google 实际状态并幂等确认；缓存或本机声明不能解锁。

    上游失败时中止整轮刷新，不能将查询失败误判为付费用户已失去权益。
    """
    now = now or datetime.now(timezone.utc)
    lifetime = False
    subscriptions = []
    for product, token in rows:
        data = publisher.get(product, token)
        if data is None:  # Google 已明确返回 404／410。
            continue
        if product == 'iassets_pro_lifetime':
            if data.get('purchaseState') != 0 or data.get('consumptionState', 0) != 0:
                continue
            if data.get('quantity', 1) != 1:
                raise VerificationError()
            if data.get('acknowledgementState') == 0:
                publisher.acknowledge(product, token)
            lifetime = True
            continue
        if data.get('subscriptionState') not in {
                'SUBSCRIPTION_STATE_ACTIVE', 'SUBSCRIPTION_STATE_IN_GRACE_PERIOD',
                'SUBSCRIPTION_STATE_CANCELED'}:
            continue
        for item in data.get('lineItems', []):
            if item.get('productId') != product:
                continue
            try:
                expiry = datetime.fromisoformat(item['expiryTime'].replace('Z', '+00:00'))
                if expiry.tzinfo is None:
                    raise VerificationError()
            except (KeyError, TypeError, ValueError) as error:
                raise VerificationError() from error
            if expiry <= now:
                continue
            if data.get('acknowledgementState') == 'ACKNOWLEDGEMENT_STATE_PENDING':
                publisher.acknowledge(product, token)
            subscriptions.append((expiry, item.get('autoRenewingPlan', {}).get('autoRenewEnabled', False)))
    result = {'kind': 'lifetime' if lifetime else 'free'}
    if subscriptions:
        expiry, renewing = max(subscriptions, key=lambda row: row[0])
        result.update(kind='lifetime' if lifetime else 'subscription',
                      expiresAt=expiry.isoformat().replace('+00:00', 'Z'),
                      willAutoRenew=renewing)
    return result
