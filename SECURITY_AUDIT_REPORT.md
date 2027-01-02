# Seeder.play — Security Audit & Remediation Report

**Audit Date:** 2027-01-02  
**Scope:** Flutter mobile app (`mobile/`), React/Vite web client (`frontend/`), Vercel Node serverless backend (`api/`), Supabase tables (`seeder_users`, `seeder_sessions`, `seeder_device_bindings`, `seeder_login_challenges`), Firebase Authentication, Firestore, and Firebase Realtime Database.

---

## 1. Security Findings & Remediation Matrix

| Vulnerability | Severity | Evidence | Root cause | Fix | Verification | Status |
|---|---|---|---|---|---|---|
| Hardcoded OTP Backdoor (`123456`) & OTP Disclosure | **Critical** | `api/auth.js` (`send-otp`, `verify-otp`, `email-send-otp`) | `verify-otp` accepted `code === '123456'` for any phone; `send-otp` and `email-send-otp` returned the plaintext `otp` in HTTP 200 JSON. | Removed `'123456'` backdoor; switched OTP generation to `crypto.randomInt(100000, 1000000)`; hashed OTPs with SHA-256 + `crypto.timingSafeEqual`; stopped returning `otp` in responses; added 5-attempt lockout & per-IP/recipient rate limiting. | Automated Node test (`api/security.test.js`) verified `send-otp` omits `otp` and `verify-otp` rejects `123456` with HTTP 400. | **Fixed** |
| Offline Email OTP Verification Bypass | **Critical** | `frontend/src/services/storage.ts` (`verifyEmailOtpApi`) | `catch (err)` block granted full `google:<email>` session if network call failed and `code.trim().length >= 4`. | Removed offline login fallback in `catch`; errors now fail closed. | TypeScript & Vite production build (`npm run build`) passed with 0 errors. | **Fixed** |
| Unauthenticated Backend Auth, Sync & FCM Push APIs (IDOR) | **Critical** | `api/auth.js` (`google`, `twitter`, `github`, `send-login-push`), `api/sync.js` | Endpoints trusted client-supplied `email`/`userId`/`fcmTokens` with no Firebase ID token check and issued predictable base64 tokens. | Created `api/_security.js` (`verifyFirebaseIdToken` RS256 JWKS verification for `playmusic-1bcca`); enforced `401` on missing/invalid tokens and `403` on `userId` mismatch in `/api/sync` and `/api/auth`; replaced base64 tokens with HMAC-SHA256 tokens. | Automated Node test (`api/security.test.js`) verified `401` rejection for unauthenticated `/api/sync`, `/api/auth?action=google`, and `send-login-push`. | **Fixed** |
| Unauthenticated Direct Supabase PostgREST Writes | **Critical** | `mobile/lib/services/supabase_service.dart`, `frontend/src/services/supabase.ts` | Clients queried Supabase directly with only the publishable `apikey` (`sb_publishable_...`) and no user JWT, requiring permissive RLS. | Authored strict `supabase_rls.sql` (RLS + `FORCE ROW LEVEL SECURITY` + `seeder_owns_record()` denying `anon` access); routed privileged challenge & sync operations through verified backend endpoints (`/api/sync`, `/api/challenge`). | SQL policies authored & reviewed; backend tests verified `401` on unauthenticated access. *(Requires applying `supabase_rls.sql` + setting `SUPABASE_SERVICE_ROLE_KEY` in Vercel.)* | **Needs validation** (DB apply pending) |
| Open Firebase RTDB & Firestore Paths | **Critical** | `mobile/lib/screens/qr_scanner_screen.dart`, `frontend/src/services/storage.ts`, `api/auth.js` | No `firestore.rules` or `database.rules.json` existed in repo; `seeder_qr_sessions` and `seeder_email_otps` were accessed unauthenticated. | Authored least-privilege `firestore.rules` and `database.rules.json` (default deny, owner-only `users`/`seeder_sessions`/`seeder_device_bindings`/`seeder_login_challenges`, read-only `seeder_config`/`seeder_notifications`, locked `seeder_email_otps`, atomic non-consumed `seeder_qr_sessions`). | Rules authored cleanly. *(Requires deploying `firestore.rules` & `database.rules.json` via Firebase CLI/Console and migrating Admin Panel writes.)* | **Needs validation** (Rules deploy pending) |
| QR Session Replay, Unbound Origin & Challenge Code Leak | **High** | `frontend/src/services/storage.ts` (`createMobileLoginChallenge`, `verifyMobileLoginChallengeCode`, `createQrLoginSessionApi`, `approveQrLoginSessionApi`), `mobile/lib/screens/qr_scanner_screen.dart` | `challengeId` embedded the 6-digit `code`; browser verified `enteredCode === actualCode` client-side; QR sessions lacked single-use `consumed` transition; `approveQrLoginSessionApi` had a hardcoded default email; `_parseQrPayload` accepted arbitrary hosts. | Added `api/qr.js` (`pollSecret` SHA-256 check, verified Firebase token approval, atomic `approved -> consumed` transition) and `api/challenge.js` (random ID without `code`, server-side `timingSafeEqual` verify, 5-attempt lockout); removed hardcoded email; pinned `_parseQrPayload` to allowed Seeder hosts (`https` enforced). | Node test (`api/security.test.js`) verified `401` on unauthenticated `/api/challenge` & `/api/qr?action=approve`; `flutter analyze` & `npm run build` passed. | **Fixed** |
| Plaintext Token Storage & Unverified Device-Binding Restore | **High** | `mobile/lib/services/cloud_sync_service.dart`, `mobile/lib/services/logout_lock_service.dart` | `_idTokenKey` and `_refreshTokenKey` were stored in plaintext `SharedPreferences`; `restorePersistentDeviceBinding()` restored user sessions by `ANDROID_ID` alone; `LogoutLockService` used unsalted SHA-256 + 64-bit legacy hash. | Added `flutter_secure_storage` (`v11.2.0`) with transparent migration from `SharedPreferences`; gated `restorePersistentDeviceBinding()` behind active Firebase session or secure token proof; upgraded `LogoutLockService` to `v3:<salt>:<hash>` (16-byte `Random.secure()` salt, 4096-round SHA-256). | `flutter test` (`test/security_test.dart`) verified salted `v3:` hash generation, distinct salts, and rejection of invalid keys; `flutter analyze` passed with 0 issues. | **Fixed** |
| Wildcard CORS & Missing Rate Limiting | **Medium** | `api/auth.js`, `api/sync.js` | `Access-Control-Allow-Origin: *` across auth/sync handlers and no request throttling on OTP/challenge endpoints. | Replaced wildcard CORS with explicit `DEFAULT_ALLOWED_ORIGINS` allowlist + `nosniff` / `DENY` / `no-referrer` headers and sliding-window rate limiting (`checkRateLimit`). | Node tests (`api/security.test.js`) verified `evil.example` receives no `Access-Control-Allow-Origin` and rate limiter blocks excess requests. | **Fixed** |
| Cleartext HTTP & Credential Scan | **Low / Info** | `mobile/android/app/src/main/AndroidManifest.xml`, `mobile/lib/`, `frontend/src/`, `api/` | Public Firebase Web API key (`AIzaSy...`) and Supabase publishable key (`sb_publishable_...`) are embedded in client apps as required by Firebase/Supabase client SDKs. | Verified `android:usesCleartextTraffic="false"` is set in `AndroidManifest.xml`; confirmed zero `service_role` keys, private keys, or SMTP passwords exist in source files. | Full repository scan confirmed no privileged secrets committed. | **Fixed** (Verified) |

---

## 2. Files Modified & Created

### Created
- `api/_security.js` — Firebase ID token RS256 JWKS verifier, CORS allowlist, security headers, sliding-window rate limiter, `timingSafeEqualStr`, Supabase env helper.
- `api/qr.js` — Hardened QR session creation (`pollSecret`), authenticated Firebase approval, and atomic one-time consumption (`approved -> consumed`).
- `api/challenge.js` — Hardened 6-digit login challenge creation, status polling (code hidden), and server-side verification with 5-attempt lockout.
- `api/security.test.js` — Automated Node security regression suite (`6/6` passing).
- `mobile/test/security_test.dart` — Automated Flutter security regression suite (`3/3` passing with `widget_test.dart`).
- `supabase_rls.sql` — Row Level Security policies for `seeder_users`, `seeder_sessions`, `seeder_device_bindings`, `seeder_login_challenges`.
- `firestore.rules` — Firestore security rules.
- `database.rules.json` — Firebase Realtime Database security rules.
- `SECURITY_AUDIT_REPORT.md` — This audit and verification report.

### Modified
- `api/auth.js` — Removed `'123456'` backdoor & OTP response leaks; enforced Firebase ID token verification on social/push endpoints; added rate limiting & HMAC tokens.
- `api/sync.js` — Enforced Firebase ID token authentication, `userId` ownership check (`403` on mismatch), and payload bounds.
- `frontend/src/services/firebase.ts` — Added `getCurrentFirebaseIdToken()`.
- `frontend/src/services/storage.ts` — Removed offline OTP length bypass and hardcoded email default; integrated `/api/qr` & `/api/challenge` with Bearer tokens.
- `mobile/pubspec.yaml` & `mobile/pubspec.lock` — Added `flutter_secure_storage: ^11.2.0`.
- `mobile/lib/services/cloud_sync_service.dart` — Migrated `_idTokenKey` / `_refreshTokenKey` to `FlutterSecureStorage`; gated hardware binding restore on auth proof.
- `mobile/lib/services/logout_lock_service.dart` — Added `v3:` per-user random-salted 4096-round SHA-256 hashing with automatic migration.
- `mobile/lib/screens/qr_scanner_screen.dart` — Enforced allowed Seeder origin/HTTPS validation and Firebase ID token approval via `/api/qr?action=approve`.

---

## 3. Remaining Risks & Deployment Steps Required

1. **Deploy `supabase_rls.sql` & Vercel Env Vars (Required Before Locking `anon`):**
   - Add `SUPABASE_SERVICE_ROLE_KEY`, `AUTH_SESSION_SECRET`, and (for FCM challenge pushes) `FIREBASE_SERVICE_ACCOUNT_JSON` in **Vercel Project Environment Variables**.
   - Run `supabase_rls.sql` in the **Supabase SQL Editor** after `SUPABASE_SERVICE_ROLE_KEY` is live in Vercel. Note: Direct client PostgREST calls in `mobile/lib/services/supabase_service.dart` and `frontend/src/services/supabase.ts` without a Supabase JWT will be blocked once `anon` policies are removed—route any remaining direct client reads/writes through `/api/sync` or a Firebase-authenticated `/api/data` proxy before enforcing `anon` deny in production.
2. **Deploy `firestore.rules` & `database.rules.json`:**
   - Deploy `firestore.rules` and `database.rules.json` to Firebase project `playmusic-1bcca`.
   - Note: `firestore.rules` restricts `seeder_config`, `seeder_notifications`, and `seeder_scheduled_notifications` writes to `request.auth.token.admin == true`. Sign in with an admin custom-claim Firebase token (or proxy via a secured admin API) in the Admin Panel before publishing `firestore.rules`, otherwise unauthenticated REST writes from the Admin Panel will return `403`.
3. **API Rate-Limiter Persistence:**
   - `api/_security.js` uses in-memory per-instance rate limiting (`Map`), which resets across cold Vercel serverless containers. For distributed brute-force protection at scale, back `checkRateLimit` with Upstash Redis / Vercel KV.
4. **Release & Build Propagation:**
   - Commit and push these changes to `origin/main` (Vercel web + API) and build/distribute the updated Flutter APK/OTA (`v1.7.11+`) so mobile users receive `FlutterSecureStorage`, salted `LogoutLockService`, and hardened `QrScannerScreen`.

---

## 4. Verification Summary

- `node --test api/security.test.js`: **6 passed, 0 failed, 0 skipped**.
- `cd frontend && npm run build` (`tsc -b && vite build`): **Passed (exit code 0)**.
- `cd mobile && flutter analyze --no-pub lib/services/cloud_sync_service.dart lib/services/logout_lock_service.dart lib/screens/qr_scanner_screen.dart`: **No issues found**.
- `cd mobile && flutter test --no-pub test/security_test.dart test/widget_test.dart`: **All 3 tests passed**.
