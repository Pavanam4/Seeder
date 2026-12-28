import React, { useEffect, useState } from 'react';
import { Check, AlertCircle, Loader2, Eye, EyeOff, Copy } from 'lucide-react';
import { getFirebaseConfig } from '../services/firebase';

interface EmailActionViewProps {
  mode: string;
  oobCode: string;
  preview?: boolean;
  copyOtp?: string;
}

type ActionStatus = 'loading' | 'reset-form' | 'submitting' | 'success' | 'error' | 'copy-otp';

export const EmailActionView: React.FC<EmailActionViewProps> = ({
  mode,
  oobCode,
  preview = false,
  copyOtp,
}) => {
  const isResetMode = mode === 'resetPassword';
  const [status, setStatus] = useState<ActionStatus>(
    copyOtp ? 'copy-otp' : preview && isResetMode ? 'reset-form' : 'loading'
  );
  const [targetEmail, setTargetEmail] = useState<string>(
    preview && isResetMode ? 'you@gmail.com' : ''
  );
  const [message, setMessage] = useState<string>(
    isResetMode ? 'Checking link…' : 'Confirming email…'
  );
  const [formError, setFormError] = useState<string | null>(null);
  const [newPassword, setNewPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const [showPassword, setShowPassword] = useState(false);
  const [showConfirm, setShowConfirm] = useState(false);
  const [copiedOtp, setCopiedOtp] = useState(false);

  useEffect(() => {
    if (copyOtp) {
      setStatus('copy-otp');
      return;
    }
    if (preview && isResetMode) {
      setStatus('reset-form');
      setTargetEmail('you@gmail.com');
      return;
    }

    let cancelled = false;

    const runAction = async () => {
      if ((mode !== 'verifyEmail' && mode !== 'resetPassword') || !oobCode) {
        if (!cancelled) {
          setStatus('error');
          setMessage('This link is invalid or incomplete.');
        }
        return;
      }

      const cfg = getFirebaseConfig();
      const apiKey = cfg?.apiKey;
      if (!apiKey) {
        if (!cancelled) {
          setStatus('error');
          setMessage('Authentication service is unavailable.');
        }
        return;
      }

      try {
        if (mode === 'resetPassword') {
          const res = await fetch(
            `https://identitytoolkit.googleapis.com/v1/accounts:resetPassword?key=${encodeURIComponent(apiKey)}`,
            {
              method: 'POST',
              headers: { 'Content-Type': 'application/json' },
              body: JSON.stringify({ oobCode }),
            }
          );
          const data = await res.json().catch(() => ({}));
          if (cancelled) return;

          if (res.ok) {
            setTargetEmail(String(data?.email || ''));
            setStatus('reset-form');
          } else {
            const err = String(data?.error?.message || '');
            setStatus('error');
            if (err.includes('EXPIRED_OOB_CODE')) {
              setMessage('This reset link has expired. Request a new one in Seeder.');
            } else if (err.includes('INVALID_OOB_CODE')) {
              setMessage('This link was already used or is no longer valid.');
            } else {
              setMessage('Could not verify this link. Request a fresh reset email.');
            }
          }
          return;
        }

        const res = await fetch(
          `https://identitytoolkit.googleapis.com/v1/accounts:update?key=${encodeURIComponent(apiKey)}`,
          {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({ oobCode }),
          }
        );

        const data = await res.json().catch(() => ({}));
        if (cancelled) return;

        if (res.ok) {
          const email = String(data?.email || '');
          setTargetEmail(email);
          setStatus('success');
          setMessage(
            email
              ? `${email} is verified. Return to Seeder to continue.`
              : 'Your email is verified. Return to Seeder to continue.'
          );
        } else {
          const err = String(data?.error?.message || '');
          setStatus('error');
          if (err.includes('EXPIRED_OOB_CODE')) {
            setMessage('This verification link has expired. Request a new one in the app.');
          } else if (err.includes('INVALID_OOB_CODE')) {
            setMessage('This link was already used or is no longer valid.');
          } else {
            setMessage('Could not verify your email. Request a new link in the app.');
          }
        }
      } catch {
        if (!cancelled) {
          setStatus('error');
          setMessage('Network error. Check your connection and try again.');
        }
      }
    };

    runAction();
    return () => {
      cancelled = true;
    };
  }, [mode, oobCode, preview, isResetMode, copyOtp]);

  const handlePasswordSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    setFormError(null);

    if (newPassword.length < 6) {
      setFormError('Use at least 6 characters.');
      return;
    }
    if (newPassword !== confirmPassword) {
      setFormError('Passwords do not match.');
      return;
    }

    if (preview) {
      setStatus('success');
      setMessage('Password updated. You can now sign in on Seeder.');
      return;
    }

    const apiKey = getFirebaseConfig()?.apiKey;
    if (!apiKey) {
      setFormError('Authentication service is unavailable.');
      return;
    }

    setStatus('submitting');
    try {
      const res = await fetch(
        `https://identitytoolkit.googleapis.com/v1/accounts:resetPassword?key=${encodeURIComponent(apiKey)}`,
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ oobCode, newPassword }),
        }
      );
      const data = await res.json().catch(() => ({}));
      if (res.ok) {
        const confirmedEmail = String(data?.email || targetEmail || '');
        setTargetEmail(confirmedEmail);
        setStatus('success');
        setMessage(
          confirmedEmail
            ? `Password updated for ${confirmedEmail}.`
            : 'Your password has been updated.'
        );
      } else {
        const err = String(data?.error?.message || '');
        setStatus('reset-form');
        if (err.includes('WEAK_PASSWORD')) {
          setFormError('Choose a stronger password.');
        } else if (err.includes('EXPIRED_OOB_CODE') || err.includes('INVALID_OOB_CODE')) {
          setStatus('error');
          setMessage('This reset link expired. Request a new password reset email.');
        } else {
          setFormError('Could not update password. Try again.');
        }
      }
    } catch {
      setStatus('reset-form');
      setFormError('Network error. Try again.');
    }
  };

  const handleCopyOtp = async () => {
    if (!copyOtp) return;
    try {
      await navigator.clipboard.writeText(copyOtp);
    } catch {
      // ignore fallback
    }
    setCopiedOtp(true);
    setTimeout(() => setCopiedOtp(false), 1800);
  };

  const handleOpenApp = () => {
    window.location.href = '/';
  };

  const hasMinLen = newPassword.length >= 6;
  const passwordsMatch = newPassword.length > 0 && newPassword === confirmPassword;
  const canSubmitReset = hasMinLen && passwordsMatch && status === 'reset-form';

  const heading =
    status === 'copy-otp'
      ? 'Your code'
      : status === 'loading'
      ? isResetMode
        ? 'Checking link'
        : 'Verifying email'
      : status === 'reset-form' || status === 'submitting'
      ? 'Change password'
      : status === 'success'
      ? isResetMode
        ? 'Password updated'
        : 'Email verified'
      : isResetMode
      ? 'Link expired'
      : 'Link expired';

  return (
    <div
      style={{
        minHeight: '100vh',
        width: '100%',
        background: '#09090B',
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'center',
        padding: '24px',
        fontFamily: 'Inter, -apple-system, BlinkMacSystemFont, sans-serif',
      }}
    >
      <div
        style={{
          width: '100%',
          maxWidth: '390px',
          background: '#111115',
          borderRadius: '22px',
          border: '1px solid #1F1F27',
          padding: '34px 28px 30px',
          textAlign: status === 'reset-form' || status === 'submitting' ? 'left' : 'center',
        }}
      >
        <div
          style={{
            fontSize: '11px',
            fontWeight: 700,
            letterSpacing: '2.2px',
            color: '#71717A',
            textTransform: 'uppercase',
            marginBottom: '24px',
          }}
        >
          SEEDER
        </div>

        {status === 'copy-otp' && copyOtp && (
          <>
            <h1
              style={{
                margin: '0 0 8px',
                color: '#FFFFFF',
                fontSize: '24px',
                fontWeight: 700,
                letterSpacing: '-0.03em',
              }}
            >
              {heading}
            </h1>
            <p style={{ margin: '0 0 24px', color: '#8E8E98', fontSize: '14px' }}>
              Copy this 6-digit code back into Seeder.
            </p>
            <div
              style={{
                background: '#17171D',
                border: '1px solid #262630',
                borderRadius: '14px',
                padding: '22px 16px',
                marginBottom: '16px',
                fontFamily: 'ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace',
                fontSize: '36px',
                fontWeight: 800,
                letterSpacing: '10px',
                paddingLeft: '26px',
                color: '#FFFFFF',
                userSelect: 'all',
              }}
            >
              {copyOtp}
            </div>
            <button
              type="button"
              onClick={handleCopyOtp}
              style={{
                width: '100%',
                height: '52px',
                borderRadius: '12px',
                border: 'none',
                background: '#FFFFFF',
                color: '#09090B',
                fontSize: '15px',
                fontWeight: 700,
                cursor: 'pointer',
                display: 'inline-flex',
                alignItems: 'center',
                justifyContent: 'center',
                gap: '8px',
              }}
            >
              {copiedOtp ? <Check size={17} /> : <Copy size={16} />}
              {copiedOtp ? 'Copied' : 'Copy code'}
            </button>
          </>
        )}

        {status !== 'copy-otp' && status !== 'reset-form' && status !== 'submitting' && (
          <div
            style={{
              width: '52px',
              height: '52px',
              margin: '0 auto 20px',
              borderRadius: '16px',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              background:
                status === 'success'
                  ? 'rgba(74, 222, 128, 0.12)'
                  : status === 'error'
                  ? 'rgba(248, 113, 113, 0.12)'
                  : '#17171D',
            }}
          >
            {status === 'loading' && (
              <Loader2 size={24} color="#F4F1EA" style={{ animation: 'spin 1s linear infinite' }} />
            )}
            {status === 'success' && <Check size={26} color="#4ADE80" strokeWidth={2.5} />}
            {status === 'error' && <AlertCircle size={24} color="#F87171" />}
          </div>
        )}

        {status !== 'copy-otp' && (
          <h1
            style={{
              margin: '0 0 8px',
              color: '#FFFFFF',
              fontSize: '25px',
              fontWeight: 700,
              letterSpacing: '-0.03em',
            }}
          >
            {heading}
          </h1>
        )}

        {(status === 'reset-form' || status === 'submitting') && (
          <>
            <p
              style={{
                margin: '0 0 24px',
                color: '#8E8E98',
                fontSize: '14px',
                lineHeight: 1.5,
              }}
            >
              {targetEmail ? `For ${targetEmail}` : 'Choose a new password for your account.'}
            </p>

            <form onSubmit={handlePasswordSubmit}>
              <div style={{ marginBottom: '16px' }}>
                <div
                  style={{
                    display: 'flex',
                    justifyContent: 'space-between',
                    marginBottom: '7px',
                    fontSize: '12.5px',
                  }}
                >
                  <label style={{ color: '#E4E4E7', fontWeight: 600 }}>New password</label>
                  <span style={{ color: hasMinLen ? '#4ADE80' : '#71717A', fontWeight: 500 }}>
                    {hasMinLen ? 'Looks good' : 'Min 6 chars'}
                  </span>
                </div>
                <div
                  style={{
                    display: 'flex',
                    alignItems: 'center',
                    background: '#17171D',
                    border: '1px solid #262630',
                    borderRadius: '12px',
                    padding: '0 14px',
                    height: '48px',
                  }}
                >
                  <input
                    type={showPassword ? 'text' : 'password'}
                    value={newPassword}
                    onChange={(e) => {
                      setNewPassword(e.target.value);
                      if (formError) setFormError(null);
                    }}
                    placeholder="Enter new password"
                    autoFocus
                    style={{
                      flex: 1,
                      background: 'transparent',
                      border: 'none',
                      outline: 'none',
                      color: '#FFFFFF',
                      fontSize: '15px',
                      minWidth: 0,
                    }}
                  />
                  <button
                    type="button"
                    onClick={() => setShowPassword((v) => !v)}
                    style={{
                      background: 'none',
                      border: 'none',
                      color: '#71717A',
                      cursor: 'pointer',
                      padding: '4px',
                      display: 'flex',
                    }}
                    aria-label={showPassword ? 'Hide password' : 'Show password'}
                  >
                    {showPassword ? <EyeOff size={17} /> : <Eye size={17} />}
                  </button>
                </div>
              </div>

              <div style={{ marginBottom: '22px' }}>
                <div
                  style={{
                    display: 'flex',
                    justifyContent: 'space-between',
                    marginBottom: '7px',
                    fontSize: '12.5px',
                  }}
                >
                  <label style={{ color: '#E4E4E7', fontWeight: 600 }}>Confirm password</label>
                  {confirmPassword.length > 0 && (
                    <span style={{ color: passwordsMatch ? '#4ADE80' : '#F87171', fontWeight: 500 }}>
                      {passwordsMatch ? 'Matched' : 'Mismatch'}
                    </span>
                  )}
                </div>
                <div
                  style={{
                    display: 'flex',
                    alignItems: 'center',
                    background: '#17171D',
                    border: '1px solid #262630',
                    borderRadius: '12px',
                    padding: '0 14px',
                    height: '48px',
                  }}
                >
                  <input
                    type={showConfirm ? 'text' : 'password'}
                    value={confirmPassword}
                    onChange={(e) => {
                      setConfirmPassword(e.target.value);
                      if (formError) setFormError(null);
                    }}
                    placeholder="Confirm new password"
                    style={{
                      flex: 1,
                      background: 'transparent',
                      border: 'none',
                      outline: 'none',
                      color: '#FFFFFF',
                      fontSize: '15px',
                      minWidth: 0,
                    }}
                  />
                  <button
                    type="button"
                    onClick={() => setShowConfirm((v) => !v)}
                    style={{
                      background: 'none',
                      border: 'none',
                      color: '#71717A',
                      cursor: 'pointer',
                      padding: '4px',
                      display: 'flex',
                    }}
                    aria-label={showConfirm ? 'Hide confirm password' : 'Show confirm password'}
                  >
                    {showConfirm ? <EyeOff size={17} /> : <Eye size={17} />}
                  </button>
                </div>
              </div>

              {formError && (
                <p style={{ margin: '0 0 16px', color: '#F87171', fontSize: '13px' }}>
                  {formError}
                </p>
              )}

              <button
                type="submit"
                disabled={!canSubmitReset}
                style={{
                  width: '100%',
                  height: '52px',
                  borderRadius: '12px',
                  border: 'none',
                  background: canSubmitReset ? '#FFFFFF' : '#23232A',
                  color: canSubmitReset ? '#09090B' : '#71717A',
                  fontSize: '15px',
                  fontWeight: 700,
                  cursor: canSubmitReset ? 'pointer' : 'not-allowed',
                  display: 'inline-flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  gap: '8px',
                }}
              >
                {status === 'submitting' ? (
                  <>
                    <Loader2 size={17} style={{ animation: 'spin 1s linear infinite' }} />
                    Saving…
                  </>
                ) : (
                  'Save password'
                )}
              </button>
            </form>
          </>
        )}

        {(status === 'loading' || status === 'success' || status === 'error') && (
          <>
            <p
              style={{
                margin: '0 0 26px',
                color: '#8E8E98',
                fontSize: '14px',
                lineHeight: 1.55,
              }}
            >
              {message}
            </p>

            {status !== 'loading' && (
              <button
                type="button"
                onClick={handleOpenApp}
                style={{
                  width: '100%',
                  height: '50px',
                  borderRadius: '12px',
                  border: 'none',
                  background: '#FFFFFF',
                  color: '#09090B',
                  fontSize: '14.5px',
                  fontWeight: 700,
                  cursor: 'pointer',
                }}
              >
                Open Seeder
              </button>
            )}
          </>
        )}
      </div>

      <style>{`@keyframes spin { to { transform: rotate(360deg); } }`}</style>
    </div>
  );
};
