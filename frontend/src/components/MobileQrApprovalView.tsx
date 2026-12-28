import React, { useState, useEffect, useRef } from 'react';
import { CheckCircle2, Mail, Loader2, ArrowRight, Smartphone, Globe, ChevronDown, RotateCcw, Copy, Check } from 'lucide-react';
import { approveQrLoginSessionApi, sendEmailOtpApi, verifyEmailOtpApi, saveCurrentUser } from '../services/storage';
import { signInWithGoogleFirebase, checkGoogleRedirectResult } from '../services/firebase';

interface MobileQrApprovalViewProps {
  sessionId: string;
}

export const MobileQrApprovalView: React.FC<MobileQrApprovalViewProps> = ({ sessionId }) => {
  const [emailInput, setEmailInput] = useState('');
  const [step, setStep] = useState<'request' | 'otp' | 'success'>('request');
  const [otpCode, setOtpCode] = useState('');
  const [autoFilledOtp, setAutoFilledOtp] = useState<string | null>(null);
  const [sentNotice, setSentNotice] = useState<string | null>(null);

  const [isSendingCode, setIsSendingCode] = useState(false);
  const [isVerifyingCode, setIsVerifyingCode] = useState(false);
  const [isGoogleLoading, setIsGoogleLoading] = useState(false);
  const [errorMessage, setErrorMessage] = useState<string | null>(null);
  const [resendCooldown, setResendCooldown] = useState(0);
  const [wasResent, setWasResent] = useState(false);
  const [copiedOtp, setCopiedOtp] = useState(false);

  // Open Seeder Mobile Dropdown State
  const [isDropdownOpen, setIsDropdownOpen] = useState(false);
  const [appNotice, setAppNotice] = useState<string | null>(null);

  const [authorizedUser, setAuthorizedUser] = useState<{
    displayName: string;
    email: string;
    photoUrl?: string;
  } | null>(null);

  const otpInputRefs = useRef<(HTMLInputElement | null)[]>([]);

  // Check for incoming redirect results from Google OAuth
  useEffect(() => {
    let mounted = true;
    async function checkRedirect() {
      try {
        const res = await checkGoogleRedirectResult();
        if (!mounted) return;
        if (res.success && res.user) {
          await finalizeApproval(res.user);
        }
      } catch (err: any) {
        console.warn('[MobileQR] Redirect check error:', err);
      }
    }
    checkRedirect();
    return () => { mounted = false; };
  }, [sessionId]);

  const finalizeApproval = async (user: {
    displayName: string;
    email?: string;
    photoUrl?: string;
  }) => {
    setErrorMessage(null);
    const userEmail = user.email || 'user@gmail.com';
    const userName = user.displayName || userEmail.split('@')[0] || 'Listener';
    const photoUrl = user.photoUrl;

    try {
      const res = await approveQrLoginSessionApi(sessionId, userEmail, userName, photoUrl);
      if (res.success) {
        setAuthorizedUser({ displayName: userName, email: userEmail, photoUrl });
        setStep('success');
      } else {
        setErrorMessage(res.error || 'Failed to approve session.');
      }
    } catch (err: any) {
      setErrorMessage(err.message || 'Network error.');
    }
  };

  const handleGoogleSignIn = async () => {
    setIsGoogleLoading(true);
    setErrorMessage(null);

    try {
      const res = await signInWithGoogleFirebase(true);
      if (res.redirecting) return;
      setIsGoogleLoading(false);

      if (res.success && res.user) {
        await finalizeApproval(res.user);
      } else if (res.error) {
        if (res.error.toLowerCase().includes('unauthorized-domain') || res.error.toLowerCase().includes('authorized domain')) {
          const currentHost = window.location.hostname;
          setErrorMessage(`Domain "${currentHost}" is not authorized in Firebase. Add "${currentHost}" in Firebase Console -> Authentication -> Settings -> Authorized Domains.`);
        } else {
          setErrorMessage(res.error);
        }
      }
    } catch (err: any) {
      setIsGoogleLoading(false);
      setErrorMessage('Could not connect to Google. Use email code instead.');
    }
  };

  useEffect(() => {
    if (step !== 'otp' || resendCooldown <= 0) return;
    const t = setInterval(() => {
      setResendCooldown((prev) => (prev <= 1 ? 0 : prev - 1));
    }, 1000);
    return () => clearInterval(t);
  }, [step, resendCooldown]);

  const handleSendCode = async (emailToSend?: string, isResend = false) => {
    const targetEmail = (emailToSend || emailInput).trim().toLowerCase();
    if (!targetEmail || !targetEmail.includes('@') || !targetEmail.includes('.')) {
      setErrorMessage('Enter a valid email address.');
      return;
    }

    setIsSendingCode(true);
    setErrorMessage(null);
    setSentNotice(null);

    try {
      const res = await sendEmailOtpApi(targetEmail);
      setIsSendingCode(false);
      if (res.success) {
        setEmailInput(targetEmail);
        setResendCooldown(30);
        setWasResent(isResend);
        if (res.sentRealEmail) {
          setSentNotice(
            isResend
              ? `Fresh verification code sent to ${targetEmail}`
              : `Check Inbox or Spam — code expires in 10 minutes.`
          );
          setAutoFilledOtp(null);
          setOtpCode('');
        } else if (res.otp) {
          setSentNotice(res.message || 'Use the code below or check terminal:');
          setAutoFilledOtp(res.otp);
          setOtpCode(res.otp);
        }
        setStep('otp');
        setTimeout(() => { otpInputRefs.current[0]?.focus(); }, 100);
      } else {
        setErrorMessage(res.error || 'Failed to send code.');
      }
    } catch (err: any) {
      setIsSendingCode(false);
      setErrorMessage(err.message || 'Network error.');
    }
  };

  const handleVerifyOtp = async (codeToVerify?: string) => {
    const finalCode = (codeToVerify || otpCode).trim();
    if (!finalCode || finalCode.length < 4) {
      setErrorMessage('Enter the 6-digit code.');
      return;
    }

    setIsVerifyingCode(true);
    setErrorMessage(null);

    try {
      const res = await verifyEmailOtpApi(emailInput, finalCode);
      setIsVerifyingCode(false);
      if (res.success && res.user) {
        await finalizeApproval(res.user);
      } else {
        setErrorMessage(res.error || 'Invalid or expired code.');
      }
    } catch (err: any) {
      setIsVerifyingCode(false);
      setErrorMessage(err.message || 'Verification failed.');
    }
  };

  // Individual OTP digit handler
  const handleOtpDigitChange = (index: number, value: string) => {
    if (!/^\d*$/.test(value)) return;
    const digit = value.slice(-1);
    const newCode = otpCode.split('');
    newCode[index] = digit;
    const joined = newCode.join('').slice(0, 6);
    setOtpCode(joined);

    if (digit && index < 5) {
      otpInputRefs.current[index + 1]?.focus();
    }
    if (joined.length === 6) {
      handleVerifyOtp(joined);
    }
  };

  const handleOtpKeyDown = (index: number, e: React.KeyboardEvent) => {
    if (e.key === 'Backspace' && !otpCode[index] && index > 0) {
      otpInputRefs.current[index - 1]?.focus();
    }
  };

  const handleOtpPaste = (e: React.ClipboardEvent) => {
    e.preventDefault();
    const pasted = e.clipboardData.getData('text').replace(/\D/g, '').slice(0, 6);
    if (pasted) {
      setOtpCode(pasted);
      const focusIdx = Math.min(pasted.length, 5);
      otpInputRefs.current[focusIdx]?.focus();
      if (pasted.length === 6) {
        handleVerifyOtp(pasted);
      }
    }
  };

  const handleOpenInApp = () => {
    const currentEmail = authorizedUser?.email || emailInput.trim();
    const currentName = authorizedUser?.displayName || (currentEmail ? currentEmail.split('@')[0] : 'Listener');

    const appUrl = currentEmail
      ? `seeder://auth?email=${encodeURIComponent(currentEmail)}&name=${encodeURIComponent(currentName)}`
      : `seeder://open`;

    window.location.href = appUrl;
    setAppNotice('Launching Seeder Mobile app... If you do not have the app installed, choose "Use in Web".');
  };

  const handleOpenInWeb = () => {
    const currentEmail = authorizedUser?.email || emailInput.trim();
    const currentName = authorizedUser?.displayName || (currentEmail ? currentEmail.split('@')[0] : 'Listener');

    if (currentEmail) {
      saveCurrentUser({
        id: `google:${currentEmail}`,
        displayName: currentName,
        email: currentEmail,
        photoUrl: authorizedUser?.photoUrl,
        provider: 'google',
        createdAt: new Date().toISOString(),
      });
    }

    window.location.href = '/';
  };

  // ── RENDER ──────────────────────────────────────────────────

  return (
    <div className="mqr-screen">
      {/* ─── SUCCESS ─── */}
      {step === 'success' && authorizedUser && (
        <div className="mqr-card mqr-card--centered">
          <div className="mqr-success-icon">
            <CheckCircle2 size={48} strokeWidth={1.5} />
          </div>

          <h1 className="mqr-title">You're signed in</h1>
          <p className="mqr-subtitle">Your desktop is now unlocked. You can close this tab.</p>

          <div className="mqr-user-row">
            {authorizedUser.photoUrl ? (
              <img src={authorizedUser.photoUrl} alt="" className="mqr-user-avatar" />
            ) : (
              <div className="mqr-user-avatar mqr-user-avatar--letter">
                {authorizedUser.displayName.charAt(0).toUpperCase()}
              </div>
            )}
            <div className="mqr-user-info">
              <span className="mqr-user-name">{authorizedUser.displayName}</span>
              <span className="mqr-user-email">{authorizedUser.email}</span>
            </div>
          </div>

          {/* Open Seeder Mobile with same account dropdown */}
          <div className="mqr-mobile-switch-container">
            <button
              type="button"
              className={`mqr-mobile-switch-trigger ${isDropdownOpen ? 'open' : ''}`}
              onClick={() => setIsDropdownOpen((prev) => !prev)}
            >
              <div className="mqr-mobile-switch-label">
                <Smartphone size={16} />
                <span>Open Seeder Mobile with same account</span>
              </div>
              <ChevronDown
                size={16}
                className={`mqr-chevron ${isDropdownOpen ? 'rotated' : ''}`}
              />
            </button>

            {isDropdownOpen && (
              <div className="mqr-mobile-switch-menu">
                <button
                  type="button"
                  className="mqr-mobile-switch-item"
                  onClick={handleOpenInApp}
                >
                  <div className="mqr-switch-item-icon">
                    <Smartphone size={18} />
                  </div>
                  <div className="mqr-switch-item-text">
                    <strong>Use App</strong>
                    <span>Open in Seeder Mobile app</span>
                  </div>
                </button>

                <button
                  type="button"
                  className="mqr-mobile-switch-item"
                  onClick={handleOpenInWeb}
                >
                  <div className="mqr-switch-item-icon">
                    <Globe size={18} />
                  </div>
                  <div className="mqr-switch-item-text">
                    <strong>Use in Web</strong>
                    <span>Open mobile web player</span>
                  </div>
                </button>
              </div>
            )}

            {appNotice && (
              <div className="mqr-app-notice">
                {appNotice}
              </div>
            )}
          </div>

          <button
            type="button"
            className="mqr-btn mqr-btn--ghost"
            onClick={() => {
              setStep('request');
              setOtpCode('');
              setAuthorizedUser(null);
              setEmailInput('');
              setIsDropdownOpen(false);
              setAppNotice(null);
            }}
          >
            Use a different account
          </button>
        </div>
      )}

      {/* ─── OTP (MINIMAL EMAIL SENT) ─── */}
      {step === 'otp' && (
        <div className="mqr-card mqr-card--centered">
          <h1 className="mqr-title">Check your inbox</h1>
          <p className="mqr-subtitle">
            Code sent to <strong>{emailInput}</strong>
          </p>

          {sentNotice && (
            <div className={`mqr-notice ${wasResent ? 'mqr-notice--resent' : ''}`}>{sentNotice}</div>
          )}

          {errorMessage && (
            <div className="mqr-error">{errorMessage}</div>
          )}

          {autoFilledOtp && (
            <button
              type="button"
              className="mqr-btn mqr-btn--primary"
              onClick={() => {
                navigator.clipboard?.writeText(autoFilledOtp).catch(() => {});
                setCopiedOtp(true);
                setTimeout(() => setCopiedOtp(false), 1800);
                setOtpCode(autoFilledOtp);
                handleVerifyOtp(autoFilledOtp);
              }}
            >
              {copiedOtp ? <Check size={17} /> : <Copy size={16} />}
              {copiedOtp ? 'Copied' : `Copy code · ${autoFilledOtp}`}
            </button>
          )}

          <div className="mqr-otp-boxes" onPaste={handleOtpPaste}>
            {[0, 1, 2, 3, 4, 5].map((i) => (
              <input
                key={i}
                ref={(el) => { otpInputRefs.current[i] = el; }}
                type="text"
                inputMode="numeric"
                maxLength={1}
                className="mqr-otp-digit"
                value={otpCode[i] || ''}
                onChange={(e) => handleOtpDigitChange(i, e.target.value)}
                onKeyDown={(e) => handleOtpKeyDown(i, e)}
                autoFocus={i === 0}
              />
            ))}
          </div>

          <button
            type="button"
            className="mqr-btn mqr-btn--primary"
            onClick={() => handleVerifyOtp()}
            disabled={isVerifyingCode || otpCode.length < 6}
          >
            {isVerifyingCode ? (
              <><Loader2 size={18} className="animate-spin" /> Verifying...</>
            ) : (
              'Continue'
            )}
          </button>

          <div className="mqr-otp-footer">
            {resendCooldown > 0 ? (
              <span className="mqr-resend-timer">Resend in 0:{resendCooldown.toString().padStart(2, '0')}</span>
            ) : (
              <button
                type="button"
                className="mqr-link"
                onClick={() => handleSendCode(emailInput, true)}
                disabled={isSendingCode}
              >
                <RotateCcw size={12} style={{ display: 'inline', marginRight: 5 }} />
                {isSendingCode ? 'Sending...' : 'Resend code'}
              </button>
            )}
            <span className="mqr-dot">·</span>
            <button
              type="button"
              className="mqr-link"
              onClick={() => { setStep('request'); setOtpCode(''); setErrorMessage(null); setWasResent(false); setCopiedOtp(false); }}
            >
              Change email
            </button>
          </div>
        </div>
      )}

      {/* ─── REQUEST (initial) ─── */}
      {step === 'request' && (
        <div className="mqr-card">
          <div className="mqr-request-header">
            <div className="mqr-logo-mark">
              <svg width="20" height="20" viewBox="0 0 24 24" fill="none">
                <rect x="3" y="3" width="18" height="18" rx="4" stroke="#fff" strokeWidth="1.5"/>
                <path d="M9 8l6 4-6 4V8z" fill="#fff"/>
              </svg>
            </div>
            <span className="mqr-brand">Seeder</span>
          </div>

          <h1 className="mqr-title">Authorize desktop</h1>
          <p className="mqr-subtitle">Sign in to approve the desktop session</p>

          {errorMessage && (
            <div className="mqr-error">{errorMessage}</div>
          )}

          {/* Google button */}
          <button
            type="button"
            className="mqr-btn mqr-btn--google"
            onClick={handleGoogleSignIn}
            disabled={isGoogleLoading}
          >
            {isGoogleLoading ? (
              <><Loader2 size={18} className="animate-spin" /> Connecting...</>
            ) : (
              <>
                <svg width="18" height="18" viewBox="0 0 24 24">
                  <path fill="#4285F4" d="M22.56 12.25c0-.78-.07-1.53-.2-2.25H12v4.26h5.92c-.26 1.37-1.04 2.53-2.21 3.31v2.77h3.57c2.08-1.92 3.28-4.74 3.28-8.09z"/>
                  <path fill="#34A853" d="M12 23c2.97 0 5.46-.98 7.28-2.66l-3.57-2.77c-.98.66-2.23 1.06-3.71 1.06-2.86 0-5.29-1.93-6.16-4.53H2.18v2.84C3.99 20.53 7.7 23 12 23z"/>
                  <path fill="#FBBC05" d="M5.84 14.09c-.22-.66-.35-1.36-.35-2.09s.13-1.43.35-2.09V7.06H2.18C1.43 8.55 1 10.22 1 12s.43 3.45 1.18 4.94l2.85-2.22.81-.63z"/>
                  <path fill="#EA4335" d="M12 5.38c1.62 0 3.06.56 4.21 1.64l3.15-3.15C17.45 2.09 14.97 1 12 1 7.7 1 3.99 3.47 2.18 7.06l3.66 2.84c.87-2.6 3.3-4.52 6.16-4.52z"/>
                </svg>
                Continue with Google
              </>
            )}
          </button>

          <div className="mqr-divider">
            <div className="mqr-divider-line" />
            <span className="mqr-divider-text">or</span>
            <div className="mqr-divider-line" />
          </div>

          {/* Email input */}
          <div className="mqr-email-field">
            <Mail size={16} className="mqr-email-icon" />
            <input
              type="email"
              className="mqr-email-input"
              placeholder="Enter your email"
              value={emailInput}
              onChange={(e) => { setEmailInput(e.target.value); setErrorMessage(null); }}
              onKeyDown={(e) => { if (e.key === 'Enter') handleSendCode(); }}
            />
          </div>

          <button
            type="button"
            className="mqr-btn mqr-btn--primary"
            onClick={() => handleSendCode()}
            disabled={isSendingCode || !emailInput.trim()}
          >
            {isSendingCode ? (
              <><Loader2 size={18} className="animate-spin" /> Sending code...</>
            ) : (
              <>Send verification code <ArrowRight size={16} /></>
            )}
          </button>

          {/* Open Seeder Mobile with same account dropdown */}
          <div className="mqr-mobile-switch-container">
            <button
              type="button"
              className={`mqr-mobile-switch-trigger ${isDropdownOpen ? 'open' : ''}`}
              onClick={() => setIsDropdownOpen((prev) => !prev)}
            >
              <div className="mqr-mobile-switch-label">
                <Smartphone size={16} />
                <span>Open Seeder Mobile with same account</span>
              </div>
              <ChevronDown
                size={16}
                className={`mqr-chevron ${isDropdownOpen ? 'rotated' : ''}`}
              />
            </button>

            {isDropdownOpen && (
              <div className="mqr-mobile-switch-menu">
                <button
                  type="button"
                  className="mqr-mobile-switch-item"
                  onClick={handleOpenInApp}
                >
                  <div className="mqr-switch-item-icon">
                    <Smartphone size={18} />
                  </div>
                  <div className="mqr-switch-item-text">
                    <strong>Use App</strong>
                    <span>Open in Seeder Mobile app</span>
                  </div>
                </button>

                <button
                  type="button"
                  className="mqr-mobile-switch-item"
                  onClick={handleOpenInWeb}
                >
                  <div className="mqr-switch-item-icon">
                    <Globe size={18} />
                  </div>
                  <div className="mqr-switch-item-text">
                    <strong>Use in Web</strong>
                    <span>Open mobile web player</span>
                  </div>
                </button>
              </div>
            )}

            {appNotice && (
              <div className="mqr-app-notice">
                {appNotice}
              </div>
            )}
          </div>

          <p className="mqr-footer-note">Session expires in 5 minutes</p>
        </div>
      )}
    </div>
  );
};
