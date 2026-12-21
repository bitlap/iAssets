"""部署在具备请求／IP 限流的 HTTPS 代理后，关闭访问日志。

使用工作负载身份或默认凭据，App 不含服务账号私钥；没有资产账本接口。
"""
import os
from datetime import datetime, timezone
from urllib.parse import quote

import google.auth
from google.auth.transport.requests import AuthorizedSession
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel, Field

from .verification import (PACKAGE, VerificationError, purchases_from_payload,
                           validate_integrity, verify_entitlements)

app = FastAPI(docs_url=None, redoc_url=None, openapi_url=None)


class PurchaseRequest(BaseModel):
    payload: str = Field(min_length=1, max_length=90000)
    integrityToken: str = Field(min_length=1, max_length=30000)


class GooglePublisher:
    def __init__(self, session):
        self.session = session

    def _url(self, product, token, acknowledge=False):
        root = f'https://androidpublisher.googleapis.com/androidpublisher/v3/applications/{PACKAGE}/purchases/'
        if product != 'iassets_pro_lifetime' and not acknowledge:
            return root + f'subscriptionsv2/tokens/{quote(token, safe="")}'
        kind = 'products' if product == 'iassets_pro_lifetime' else 'subscriptions'
        return root + f'{kind}/{product}/tokens/{quote(token, safe="")}' + (':acknowledge' if acknowledge else '')

    def get(self, product, token):
        response = self.session.get(self._url(product, token), timeout=15)
        if response.status_code in (404, 410):
            return None
        if response.status_code != 200:
            raise VerificationError()
        return response.json()

    def acknowledge(self, product, token):
        response = self.session.post(self._url(product, token, True), json={}, timeout=15)
        if response.status_code not in (200, 204):
            # 确认结果不明时，下次先 GET 再重试。
            raise VerificationError()


@app.post('/verify')
def verify(request: PurchaseRequest):
    certificates = set(filter(None, os.environ.get('PLAY_CERTIFICATE_DIGESTS', '').split(',')))
    if not certificates:
        raise HTTPException(503, 'Verification unavailable')
    try:
        rows = purchases_from_payload(request.payload)
        credentials, _ = google.auth.default(scopes=[
            'https://www.googleapis.com/auth/androidpublisher',
            'https://www.googleapis.com/auth/playintegrity'])
        with AuthorizedSession(credentials) as session:
            response = session.post(
                f'https://playintegrity.googleapis.com/v1/{PACKAGE}:decodeIntegrityToken',
                json={'integrity_token': request.integrityToken}, timeout=15)
            if response.status_code != 200:
                raise VerificationError()
            validate_integrity(response.json().get('tokenPayloadExternal', {}),
                               request.payload, certificates, datetime.now(timezone.utc))
            return verify_entitlements(rows, GooglePublisher(session))
    except Exception:
        # 不传播含购买令牌 URL 的 HTTP 异常。
        raise HTTPException(503, 'Verification unavailable') from None
