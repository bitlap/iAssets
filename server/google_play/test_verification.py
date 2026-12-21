import hashlib
import json
import unittest
from datetime import datetime, timedelta, timezone

from .verification import (PACKAGE, VerificationError, purchases_from_payload,
                           validate_integrity, verify_entitlements)

NOW = datetime(2026, 12, 21, tzinfo=timezone.utc)


class Publisher:
    def __init__(self, data):
        self.data = data
        self.acknowledged = []

    def get(self, product, token):
        return self.data[token]

    def acknowledge(self, product, token):
        self.acknowledged.append(token)


class VerificationTests(unittest.TestCase):
    def subscription(self, state='SUBSCRIPTION_STATE_ACTIVE', days=2):
        return {'subscriptionState': state,
                'acknowledgementState': 'ACKNOWLEDGEMENT_STATE_PENDING',
                'lineItems': [{'productId': 'iassets_pro_monthly',
                               'expiryTime': (NOW + timedelta(days=days)).isoformat(),
                               'autoRenewingPlan': {'autoRenewEnabled': False}}]}

    def test_active_grace_and_canceled_until_real_expiry(self):
        for state in ['SUBSCRIPTION_STATE_ACTIVE', 'SUBSCRIPTION_STATE_IN_GRACE_PERIOD', 'SUBSCRIPTION_STATE_CANCELED']:
            publisher = Publisher({'test-token': self.subscription(state)})
            result = verify_entitlements([('iassets_pro_monthly', 'test-token')], publisher, NOW)
            self.assertEqual(result['kind'], 'subscription')
            self.assertFalse(result['willAutoRenew'])
            self.assertEqual(publisher.acknowledged, ['test-token'])

    def test_expired_hold_paused_pending_and_revoked_never_unlock(self):
        for state in ['SUBSCRIPTION_STATE_EXPIRED', 'SUBSCRIPTION_STATE_ON_HOLD',
                      'SUBSCRIPTION_STATE_PAUSED', 'SUBSCRIPTION_STATE_PENDING']:
            publisher = Publisher({'t': self.subscription(state)})
            self.assertEqual(verify_entitlements([('iassets_pro_monthly', 't')], publisher, NOW), {'kind': 'free'})
            self.assertFalse(publisher.acknowledged)
        publisher = Publisher({'t': self.subscription(days=-1)})
        self.assertEqual(verify_entitlements([('iassets_pro_monthly', 't')], publisher, NOW), {'kind': 'free'})

    def test_lifetime_and_existing_subscription_warning(self):
        publisher = Publisher({'l': {'purchaseState': 0, 'acknowledgementState': 0}, 's': self.subscription()})
        result = verify_entitlements([('iassets_pro_lifetime', 'l'), ('iassets_pro_monthly', 's')], publisher, NOW)
        self.assertEqual(result['kind'], 'lifetime')
        self.assertIn('expiresAt', result)
        for state in [1, 2]:
            publisher = Publisher({'l': {'purchaseState': state}})
            self.assertEqual(verify_entitlements([('iassets_pro_lifetime', 'l')], publisher, NOW), {'kind':'free'})

    def test_wrong_product_missing_token_and_token_reuse_rejected(self):
        for rows in [[], [{'productId':'fake','purchaseToken':'t'}],
                     [{'productId':'iassets_pro_monthly','purchaseToken':''}],
                     [{'productId':p,'purchaseToken':'same'} for p in ['iassets_pro_monthly','iassets_pro_yearly']]]:
            with self.assertRaises(VerificationError):
                purchases_from_payload(json.dumps({'purchases': rows}))
        publisher = Publisher({'t':self.subscription()})
        self.assertEqual(verify_entitlements([('iassets_pro_yearly','t')],publisher,NOW), {'kind':'free'})

    def test_integrity_binds_exact_payload_package_certificate_license_and_time(self):
        payload = '{"purchases":[]}'
        verdict = {'requestDetails': {'requestPackageName':PACKAGE, 'requestHash':hashlib.sha256(payload.encode()).hexdigest(), 'timestampMillis':str(int(NOW.timestamp()*1000))},
                   'appIntegrity':{'appRecognitionVerdict':'PLAY_RECOGNIZED','packageName':PACKAGE,'certificateSha256Digest':['test-digest']},
                   'accountDetails':{'appLicensingVerdict':'LICENSED'}}
        validate_integrity(verdict,payload,{'test-digest'},NOW)
        for mutate in [lambda v:v['requestDetails'].update(requestHash='wrong'),
                       lambda v:v['requestDetails'].update(timestampMillis='0'),
                       lambda v:v['appIntegrity'].update(packageName='fake'),
                       lambda v:v['appIntegrity'].update(certificateSha256Digest=['wrong']),
                       lambda v:v['accountDetails'].update(appLicensingVerdict='UNLICENSED')]:
            altered = json.loads(json.dumps(verdict)); mutate(altered)
            with self.assertRaises(VerificationError): validate_integrity(altered,payload,{'test-digest'},NOW)
        with self.assertRaises(VerificationError): validate_integrity({},payload,{'test-digest'},NOW)


if __name__ == '__main__':
    unittest.main()
