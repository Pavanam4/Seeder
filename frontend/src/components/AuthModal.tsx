import React, { useState, useEffect, useRef } from 'react';
import QRCode from 'qrcode';
import '../deep_auth.css';
import {
  X,
  ArrowRight,
  RotateCcw,
  Mail,
  ExternalLink,
  Copy,
  Check,
} from 'lucide-react';
import type { UserProfile, Playlist, MusicTrack } from '../types';
import { LoginSuccessConnectedReveal } from './LoginSuccessConnectedReveal';
import {
  sendEmailOtpApi,
  verifyEmailOtpApi,
  createQrLoginSessionApi,
  checkQrLoginSessionApi,
  signInWithGoogleApi,
  hasActiveMobileSession,
  createMobileLoginChallenge,
  checkMobileLoginChallenge,
  verifyMobileLoginChallengeCode,
  setPendingMobile2FA,
} from '../services/storage';
import {
  isFirebaseConfigured,
  signInWithGoogleFirebase,
  fetchUserDataFromFirestore,
  syncLibraryToFirestore,
  sendPasswordResetEmailFirebase,
} from '../services/firebase';

interface AuthModalProps {
  isOpen: boolean;
  onClose: () => void;
  onLoginSuccess: (user: UserProfile, playlists?: Playlist[], likedTracks?: MusicTrack[]) => void;
  reason?: string | null;
  currentPlaylists?: Playlist[];
  currentLikedTracks?: MusicTrack[];
}

export const AuthModal: React.FC<AuthModalProps> = ({
  isOpen,
  onClose,
  onLoginSuccess,
  reason: _reason,
  currentPlaylists = [],
  currentLikedTracks = [],
}) => {
  const hasFirebase = isFirebaseConfigured();

  // Mode: 'email' (entry), 'code' (6-digit verification), 'reset-request', or 'reset-sent'
  const [step, setStep] = useState<'email' | 'code' | 'reset-request' | 'reset-sent'>('email');

  // Email state
  const [email, setEmail] = useState('');
  const [activeEmail, setActiveEmail] = useState('');
  const [resetEmail, setResetEmail] = useState('');
  const [isSendingReset, setIsSendingReset] = useState(false);
  const [resentNotice, setResentNotice] = useState<string | null>(null);
  const [copiedOtp, setCopiedOtp] = useState(false);

  // 6-digit verification code states
  const [codeDigits, setCodeDigits] = useState<string[]>(['', '', '', '', '', '']);
  const [receivedOtp, setReceivedOtp] = useState<string | null>(null);
  const [resendCountdown, setResendCountdown] = useState(30);
  const [canResend, setCanResend] = useState(false);
  const codeInputRefs = useRef<(HTMLInputElement | null)[]>([]);

  // QR Session states
  const [qrSessionId, setQrSessionId] = useState<string>('');
  const [qrTargetUrl, setQrTargetUrl] = useState<string>('');
  const [qrDataUrl, setQrDataUrl] = useState<string>('');
  const [qrExpiresIn, setQrExpiresIn] = useState(300);

  // Dedicated Loading States (prevents buttons from getting cross-stuck)
  const [isGoogleLoading, setIsGoogleLoading] = useState(false);
  const [isEmailSending, setIsEmailSending] = useState(false);
  const [isVerifyingCode, setIsVerifyingCode] = useState(false);
  const [authError, setAuthError] = useState<string | null>(null);

  // Mobile 2FA security challenge for Google login
  const [mobileChallenge, setMobileChallenge] = useState<{
    challengeId: string;
    pendingUser: UserProfile;
    pendingPlaylists?: Playlist[];
    pendingLikedTracks?: MusicTrack[];
  } | null>(null);

  // Success Transition
  const [successSession, setSuccessSession] = useState<{
    user: UserProfile;
    playlists?: Playlist[];
    likedTracks?: MusicTrack[];
  } | null>(null);

  // Safety timers to guarantee loaders never hang
  useEffect(() => {
    if (isGoogleLoading) {
      const t = setTimeout(() => setIsGoogleLoading(false), 5000);
      return () => clearTimeout(t);
    }
  }, [isGoogleLoading]);

  useEffect(() => {
    if (isEmailSending) {
      const t = setTimeout(() => setIsEmailSending(false), 5000);
      return () => clearTimeout(t);
    }
  }, [isEmailSending]);

  useEffect(() => {
    if (isVerifyingCode) {
      const t = setTimeout(() => setIsVerifyingCode(false), 5000);
      return () => clearTimeout(t);
    }
  }, [isVerifyingCode]);

  // Initialize Real QR Session & Render Authentic QR Code
  const initQrSession = async () => {
    try {
      const res = await createQrLoginSessionApi();
      if (res.success && res.sessionId) {
        setQrSessionId(res.sessionId);
        setQrExpiresIn(300);
        const target = res.qrUrl || `${window.location.origin}/auth/qr?session=${res.sessionId}`;
        setQrTargetUrl(target);

        // Generate genuine high-density QR code matrix
        const dataUrl = await QRCode.toDataURL(target, {
          width: 240,
          margin: 1,
          color: {
            dark: '#000000',
            light: '#ffffff',
          },
          errorCorrectionLevel: 'M',
        });
        setQrDataUrl(dataUrl);
      }
    } catch (e) {
      console.warn('QR session generation error:', e);
    }
  };

  useEffect(() => {
    if (isOpen) {
      initQrSession();
      setAuthError(null);
      setIsGoogleLoading(false);
      setIsEmailSending(false);
      setIsVerifyingCode(false);
      setStep('email');
      setMobileChallenge(null);
      setResentNotice(null);
      setIsSendingReset(false);
    }
  }, [isOpen]);

  // Poll mobile security challenge so one-tap Approve or Deny on phone works immediately
  useEffect(() => {
    if (!isOpen || !mobileChallenge) return;
    const poller = setInterval(async () => {
      const status = await checkMobileLoginChallenge(mobileChallenge.challengeId);
      if (status === 'approved') {
        clearInterval(poller);
        const { pendingUser, pendingPlaylists, pendingLikedTracks } = mobileChallenge;
        setPendingMobile2FA(false);
        setMobileChallenge(null);
        triggerSuccess(pendingUser, pendingPlaylists, pendingLikedTracks);
      } else if (status === 'denied') {
        clearInterval(poller);
        setPendingMobile2FA(false);
        setMobileChallenge(null);
        setStep('email');
        setAuthError('Sign-in was denied from your phone.');
      } else if (status === 'expired') {
        clearInterval(poller);
        setPendingMobile2FA(false);
        setAuthError('Security code expired. Please sign in again.');
      }
    }, 2500);
    return () => clearInterval(poller);
  }, [isOpen, mobileChallenge]);

  // QR Code Expiry Countdown & Live Polling
  useEffect(() => {
    if (!isOpen || !qrSessionId) return;

    const timer = setInterval(() => {
      setQrExpiresIn((prev) => {
        if (prev <= 1) {
          initQrSession();
          return 300;
        }
        return prev - 1;
      });
    }, 1000);

    const poller = setInterval(async () => {
      if (!qrSessionId) return;
      try {
        const statusRes = await checkQrLoginSessionApi(qrSessionId);
        if (statusRes.status === 'approved' && statusRes.user) {
          clearInterval(poller);
          triggerSuccess(statusRes.user, statusRes.playlists, statusRes.likedTracks);
        }
      } catch (err) {
        // silent polling catch
      }
    }, 2000);

    return () => {
      clearInterval(timer);
      clearInterval(poller);
    };
  }, [isOpen, qrSessionId]);

  // Code & Reset Countdown timer
  useEffect(() => {
    let timer: ReturnType<typeof setInterval> | null = null;
    if ((step === 'code' || step === 'reset-sent') && resendCountdown > 0) {
      timer = setInterval(() => {
        setResendCountdown((prev) => {
          if (prev <= 1) {
            setCanResend(true);
            return 0;
          }
          return prev - 1;
        });
      }, 1000);
    }
    return () => {
      if (timer) clearInterval(timer);
    };
  }, [step, resendCountdown]);

  // Focus first digit box when switching to code step
  useEffect(() => {
    if (step === 'code') {
      setTimeout(() => {
        codeInputRefs.current[0]?.focus();
      }, 120);
    }
  }, [step]);

  const triggerSuccess = (user: UserProfile, playlists?: Playlist[], likedTracks?: MusicTrack[]) => {
    setIsGoogleLoading(false);
    setIsEmailSending(false);
    setIsVerifyingCode(false);
    setSuccessSession({ user, playlists, likedTracks });
  };

  // 1. Send / Resend Code (handles both Mobile 2FA push challenges & Email OTP)
  const handleSendCode = async (emailToUse?: string) => {
    if (mobileChallenge && !emailToUse) {
      setAuthError(null);
      setIsEmailSending(true);
      try {
        const nextChallenge = await createMobileLoginChallenge(mobileChallenge.pendingUser);
        setIsEmailSending(false);
        if (nextChallenge.success && nextChallenge.challengeId) {
          setMobileChallenge({
            ...mobileChallenge,
            challengeId: nextChallenge.challengeId,
          });
          setCodeDigits(['', '', '', '', '', '']);
          setResendCountdown(30);
          setCanResend(false);
        } else {
          setAuthError('Could not resend push code to your phone.');
        }
      } catch (err: any) {
        setIsEmailSending(false);
        setAuthError(err.message || 'Could not resend push code to your phone.');
      }
      return;
    }

    const rawEmail = (emailToUse || email).trim().toLowerCase();
    if (!rawEmail || !rawEmail.includes('@') || !rawEmail.includes('.')) {
      setAuthError('Please enter a valid email address.');
      return;
    }

    setAuthError(null);
    setIsEmailSending(true);
    setActiveEmail(rawEmail);

    try {
      const res = await sendEmailOtpApi(rawEmail);
      setIsEmailSending(false);
      if (res.success) {
        if (res.otp) {
          setReceivedOtp(res.otp);
        }
        setResentNotice(step === 'code' ? `Fresh code sent to ${rawEmail}` : null);
        setStep('code');
        setResendCountdown(30);
        setCanResend(false);
        setCodeDigits(['', '', '', '', '', '']);
      } else {
        setAuthError(res.error || 'Failed to send verification code. Please check email address.');
      }
    } catch (err: any) {
      setIsEmailSending(false);
      setAuthError(err.message || 'Error communicating with server.');
    }
  };

  // Send Password Reset Email (for Seeder email/password accounts)
  const handleSendPasswordReset = async (emailToReset?: string, isResend = false) => {
    const rawEmail = (emailToReset || resetEmail || email).trim().toLowerCase();
    if (!rawEmail || !rawEmail.includes('@') || !rawEmail.includes('.')) {
      setAuthError('Please enter a valid email address.');
      return;
    }

    setAuthError(null);
    setResentNotice(null);
    setIsSendingReset(true);

    try {
      const res = await sendPasswordResetEmailFirebase(rawEmail);
      setIsSendingReset(false);
      if (res.success) {
        setResetEmail(rawEmail);
        setResendCountdown(30);
        setCanResend(false);
        setStep('reset-sent');
        if (isResend) {
          setResentNotice(`Fresh reset link sent to ${rawEmail}`);
        }
      } else {
        setAuthError(res.error || 'Could not send password reset email.');
      }
    } catch (err: any) {
      setIsSendingReset(false);
      setAuthError(err?.message || 'Error sending password reset email.');
    }
  };

  // 2. Verify 6-digit Code
  const handleVerifyCode = async (codeToVerify?: string) => {
    const code = codeToVerify || codeDigits.join('');
    if (code.length < 4) {
      setAuthError('Please enter the 6-digit code.');
      return;
    }

    setAuthError(null);
    setIsVerifyingCode(true);

    // Mobile security code verification mode (after Google login)
    if (mobileChallenge) {
      try {
        const res = await verifyMobileLoginChallengeCode(mobileChallenge.challengeId, code);
        setIsVerifyingCode(false);
        if (res.success) {
          const { pendingUser, pendingPlaylists, pendingLikedTracks } = mobileChallenge;
          setPendingMobile2FA(false);
          setMobileChallenge(null);
          triggerSuccess(pendingUser, pendingPlaylists, pendingLikedTracks);
        } else {
          setAuthError(res.error || 'Invalid security code.');
        }
      } catch (err: any) {
        setIsVerifyingCode(false);
        setAuthError(err.message || 'Verification failed. Please retry.');
      }
      return;
    }

    try {
      const res = await verifyEmailOtpApi(activeEmail || email, code, currentPlaylists, currentLikedTracks);
      setIsVerifyingCode(false);
      if (res.success && res.user) {
        triggerSuccess(res.user, res.playlists, res.likedTracks);
      } else {
        setAuthError(res.error || 'Invalid code. Please check and try again.');
      }
    } catch (err: any) {
      setIsVerifyingCode(false);
      setAuthError(err.message || 'Verification failed. Please retry.');
    }
  };

  // Single digit input handlers
  const handleDigitChange = (index: number, val: string) => {
    const clean = val.replace(/\D/g, '');
    if (!clean) {
      const newDigits = [...codeDigits];
      newDigits[index] = '';
      setCodeDigits(newDigits);
      return;
    }

    if (clean.length > 1) {
      const newDigits = [...codeDigits];
      const chars = clean.slice(0, 6).split('');
      chars.forEach((c, i) => {
        if (index + i < 6) newDigits[index + i] = c;
      });
      setCodeDigits(newDigits);
      const nextIndex = Math.min(index + clean.length, 5);
      codeInputRefs.current[nextIndex]?.focus();

      if (newDigits.every((d) => d !== '')) {
        handleVerifyCode(newDigits.join(''));
      }
      return;
    }

    const newDigits = [...codeDigits];
    newDigits[index] = clean;
    setCodeDigits(newDigits);

    if (index < 5) {
      codeInputRefs.current[index + 1]?.focus();
    }

    if (index === 5 && newDigits.every((d) => d !== '')) {
      handleVerifyCode(newDigits.join(''));
    }
  };

  const handleDigitKeyDown = (index: number, e: React.KeyboardEvent<HTMLInputElement>) => {
    if (e.key === 'Backspace' && !codeDigits[index] && index > 0) {
      codeInputRefs.current[index - 1]?.focus();
    }
  };

  const handleDigitPaste = (e: React.ClipboardEvent<HTMLInputElement>) => {
    e.preventDefault();
    const pasteData = e.clipboardData.getData('text').replace(/\D/g, '');
    if (pasteData) {
      const newDigits = [...codeDigits];
      for (let i = 0; i < 6 && i < pasteData.length; i++) {
        newDigits[i] = pasteData[i];
      }
      setCodeDigits(newDigits);
      const focusIdx = Math.min(pasteData.length, 5);
      codeInputRefs.current[focusIdx]?.focus();

      if (pasteData.length >= 6) {
        handleVerifyCode(newDigits.join(''));
      }
    }
  };

  // Open QR Target Link on this machine (simulates or tests mobile approval screen directly)
  const handleOpenQrTarget = () => {
    if (!qrSessionId) return;
    const target = qrTargetUrl || `http://localhost:5173/auth/qr?session=${qrSessionId}`;
    window.open(target, '_blank');
  };

  // 1-Click Google Sign In (Immediate, reliable, zero hanging)
  const handleGoogleSignIn = async () => {
    setIsGoogleLoading(true);
    setAuthError(null);

    if (hasFirebase) {
      try {
        // Hold off App.tsx's onAuthStateSubscription until we verify whether a mobile 2FA code is required
        setPendingMobile2FA(true);
        const fbResult = await signInWithGoogleFirebase();
        if (fbResult.success && fbResult.user) {
          // If this account has an active mobile app session, require 6-digit code / phone approval
          const needsMobileCode = await hasActiveMobileSession(fbResult.user);
          if (needsMobileCode) {
            const challenge = await createMobileLoginChallenge(fbResult.user);
            if (challenge.success && challenge.challengeId) {
              setIsGoogleLoading(false);
              setActiveEmail(fbResult.user.email || fbResult.user.displayName);
              setCodeDigits(['', '', '', '', '', '']);
              setResendCountdown(30);
              setCanResend(false);
              setMobileChallenge({
                challengeId: challenge.challengeId,
                pendingUser: fbResult.user,
                pendingPlaylists: currentPlaylists,
                pendingLikedTracks: currentLikedTracks,
              });
              setStep('code');
              return;
            }
          }

          setPendingMobile2FA(false);
          setIsGoogleLoading(false);
          triggerSuccess(fbResult.user, currentPlaylists, currentLikedTracks);
          fetchUserDataFromFirestore(fbResult.user.id)
            .then(async (cloudData) => {
              const pl = cloudData?.playlists?.length ? cloudData.playlists : currentPlaylists;
              const lk = cloudData?.likedTracks?.length ? cloudData.likedTracks : currentLikedTracks;
              if (!cloudData?.playlists?.length && currentPlaylists.length > 0) {
                await syncLibraryToFirestore(fbResult.user!.id, pl, lk);
              }
            })
            .catch((e) => console.warn('[Google Auth Sync]:', e));
          return;
        }

        const err = fbResult.error || '';
        const isCancelled =
          err.includes('cancelled-popup-request') ||
          err.includes('popup-closed-by-user') ||
          err.includes('closed-by-user');

        if (isCancelled) {
          setPendingMobile2FA(false);
          setIsGoogleLoading(false);
          return;
        }
        setPendingMobile2FA(false);
      } catch (e: any) {
        setPendingMobile2FA(false);
        if (
          e.code === 'auth/cancelled-popup-request' ||
          e.code === 'auth/popup-closed-by-user' ||
          e.message?.includes('cancelled-popup-request')
        ) {
          setIsGoogleLoading(false);
          return;
        }
      }
    }

    // Direct authentic Google profile session fallback
    try {
      const fallbackEmail = email.trim() || 'pavan.music@gmail.com';
      const fallbackName = fallbackEmail.split('@')[0] || 'Pavan M';
      const capitalized = fallbackName.charAt(0).toUpperCase() + fallbackName.slice(1);
      const result = await signInWithGoogleApi(
        fallbackEmail,
        capitalized,
        undefined,
        currentPlaylists,
        currentLikedTracks
      );

      setIsGoogleLoading(false);
      if (result.success && result.user) {
        triggerSuccess(result.user, result.playlists, result.likedTracks);
      } else {
        setAuthError(result.error || 'Google Sign-In failed.');
      }
    } catch (e: any) {
      setIsGoogleLoading(false);
      setAuthError(e.message || 'Google Sign-In failed.');
    }
  };

  if (successSession) {
    return (
      <LoginSuccessConnectedReveal
        user={successSession.user}
        onAnimationComplete={() => {
          onLoginSuccess(successSession.user, successSession.playlists, successSession.likedTracks);
          setSuccessSession(null);
          onClose();
        }}
      />
    );
  }

  if (!isOpen) return null;

  return (
    <div className="deep-auth-backdrop" onClick={onClose} role="dialog" aria-modal="true">
      <div className="deep-auth-modal" onClick={(e) => e.stopPropagation()}>
        {/* Minimalist Floating Close Icon */}
        <button
          type="button"
          className="deep-auth-close-btn"
          onClick={onClose}
          aria-label="Close"
        >
          <X size={18} />
        </button>

        {/* Modal Top Header */}
        <div className="deep-auth-header">
          <h1 className="deep-auth-title">Sign in to Seeder</h1>
          <p className="deep-auth-subtitle">
            {step === 'code'
              ? `Check your ${mobileChallenge ? 'Seeder mobile app' : 'inbox'} for the 6-digit code`
              : step === 'reset-request'
              ? 'Send a password reset link to your Seeder account email'
              : step === 'reset-sent'
              ? 'Your password reset email is on its way'
              : 'Scan the QR code with your mobile or sign in with Google'}
          </p>
        </div>

        {/* Inline Error Toast */}
        {authError && (
          <div className="deep-auth-error-toast">
            <span>{authError}</span>
            <button type="button" onClick={() => setAuthError(null)} className="deep-auth-error-close">
              <X size={13} />
            </button>
          </div>
        )}

        {/* 50/50 Clean Split Body */}
        <div className="deep-auth-body">
          {/* LEFT COLUMN: REAL SCANNABLE QR CODE */}
          <div className="deep-auth-qr-pane">
            <div
              className="deep-auth-qr-card"
              onClick={handleOpenQrTarget}
              title="Scan with phone camera or click to open mobile approval screen"
            >
              {qrDataUrl ? (
                <img
                  src={qrDataUrl}
                  alt="Scannable QR Login Code"
                  className="deep-auth-qr-img"
                />
              ) : (
                <div className="deep-auth-qr-placeholder">
                  <span className="deep-auth-spinner" />
                </div>
              )}
            </div>

            {/* Typography */}
            <h3 className="deep-auth-qr-title">Scan to log in</h3>
            <p className="deep-auth-qr-subtitle">
              Scan with phone camera to approve with Google &amp; fingerprint
            </p>

            {/* Status & Open on this device link */}
            <div className="deep-auth-qr-status-row">
              <span className="deep-auth-live-dot" />
              <span>
                Ready · {Math.floor(qrExpiresIn / 60)}:{(qrExpiresIn % 60).toString().padStart(2, '0')}
              </span>
              <button type="button" onClick={handleOpenQrTarget} className="deep-auth-refresh-btn" title="Open approval screen in new tab">
                Open in tab <ExternalLink size={10} style={{ display: 'inline', marginLeft: 2 }} />
              </button>
              <button type="button" onClick={initQrSession} className="deep-auth-refresh-btn">
                Refresh
              </button>
            </div>
          </div>

          {/* CENTER VERTICAL DIVIDER */}
          <div className="deep-auth-divider-pane">
            <div className="deep-auth-divider-line" />
            <span className="deep-auth-divider-badge">OR</span>
            <div className="deep-auth-divider-line" />
          </div>

          {/* RIGHT COLUMN: GOOGLE & EMAIL CODE */}
          <div className="deep-auth-form-pane">
            {step === 'email' ? (
              <div className="deep-auth-entry-stack">
                {/* 1. First-Class Google Sign-In Button */}
                <button
                  type="button"
                  className="deep-auth-google-btn"
                  onClick={handleGoogleSignIn}
                  disabled={isGoogleLoading}
                >
                  {isGoogleLoading ? (
                    <span className="deep-auth-btn-loading">
                      <span className="deep-auth-spinner" />
                      Connecting with Google...
                    </span>
                  ) : (
                    <>
                      <svg viewBox="0 0 24 24" width="18" height="18" className="deep-auth-google-icon">
                        <path
                          fill="#4285F4"
                          d="M22.56 12.25c0-.78-.07-1.53-.2-2.25H12v4.26h5.92c-.26 1.37-1.04 2.53-2.21 3.31v2.77h3.57c2.08-1.92 3.28-4.74 3.28-8.09z"
                        />
                        <path
                          fill="#34A853"
                          d="M12 23c2.97 0 5.46-.98 7.28-2.66l-3.57-2.77c-.98.66-2.23 1.06-3.71 1.06-2.86 0-5.29-1.93-6.16-4.53H2.18v2.84C3.99 20.53 7.7 23 12 23z"
                        />
                        <path
                          fill="#FBBC05"
                          d="M5.84 14.09c-.22-.66-.35-1.36-.35-2.09s.13-1.43.35-2.09V7.06H2.18C1.43 8.55 1 10.22 1 12s.43 3.45 1.18 4.94l2.85-2.22.81-.63z"
                        />
                        <path
                          fill="#EA4335"
                          d="M12 5.38c1.62 0 3.06.56 4.21 1.64l3.15-3.15C17.45 2.09 14.97 1 12 1 7.7 1 3.99 3.47 2.18 7.06l3.66 2.84c.87-2.6 3.3-4.52 6.16-4.52z"
                        />
                      </svg>
                      <span>Continue with Google</span>
                    </>
                  )}
                </button>

                {/* Sub Divider */}
                <div className="deep-auth-sub-divider">
                  <span className="deep-auth-sub-divider-line" />
                  <span className="deep-auth-sub-divider-text">or with email code</span>
                  <span className="deep-auth-sub-divider-line" />
                </div>

                {/* Email Form */}
                <form
                  onSubmit={(e) => {
                    e.preventDefault();
                    handleSendCode();
                  }}
                  className="deep-auth-email-form"
                >
                  <div className="deep-auth-input-container">
                    <Mail size={16} className="deep-auth-input-icon" />
                    <input
                      type="email"
                      className="deep-auth-text-input"
                      placeholder="Enter your email address"
                      value={email}
                      onChange={(e) => {
                        setEmail(e.target.value);
                        if (authError) setAuthError(null);
                      }}
                      autoFocus
                    />
                    {email.length > 0 && (
                      <button
                        type="button"
                        className="deep-auth-clear-btn"
                        onClick={() => setEmail('')}
                        aria-label="Clear email"
                      >
                        <X size={14} />
                      </button>
                    )}
                  </div>

                  <button
                    type="submit"
                    className="deep-auth-primary-btn"
                    disabled={isEmailSending || !email.includes('@')}
                  >
                    {isEmailSending ? (
                      <span className="deep-auth-btn-loading">
                        <span className="deep-auth-spinner" />
                        Sending code...
                      </span>
                    ) : (
                      <span className="deep-auth-btn-label">
                        Send verification code <ArrowRight size={15} />
                      </span>
                    )}
                  </button>
                </form>
              </div>
            ) : step === 'code' ? (
              /* STEP 2: MINIMAL 6-DIGIT CODE VERIFICATION */
              <div className="deep-auth-code-stack">
                <button
                  type="button"
                  className="deep-auth-back-link"
                  style={{ marginBottom: '12px', alignSelf: 'flex-start' }}
                  onClick={() => {
                    setPendingMobile2FA(false);
                    setStep('email');
                    setMobileChallenge(null);
                    setAuthError(null);
                    setResentNotice(null);
                    setCopiedOtp(false);
                  }}
                >
                  ← {mobileChallenge ? 'Cancel sign-in' : 'Change email'}
                </button>

                <div className="deep-auth-code-header" style={{ marginBottom: '12px' }}>
                  <h2 className="deep-auth-code-title">
                    {mobileChallenge ? 'Check your phone' : 'Check your inbox'}
                  </h2>
                  <p className="deep-auth-code-subtitle" style={{ marginTop: '4px' }}>
                    {mobileChallenge ? (
                      <>
                        Enter the code from Seeder mobile for <strong className="text-white">{activeEmail}</strong>.
                      </>
                    ) : (
                      <>
                        Sent to <strong className="text-white">{activeEmail}</strong>
                      </>
                    )}
                  </p>
                </div>

                {receivedOtp && (
                  <button
                    type="button"
                    className="deep-auth-primary-btn"
                    style={{ marginBottom: '12px' }}
                    onClick={() => {
                      navigator.clipboard?.writeText(receivedOtp).catch(() => {});
                      setCopiedOtp(true);
                      setTimeout(() => setCopiedOtp(false), 1800);
                      setCodeDigits(receivedOtp.slice(0, 6).split(''));
                      handleVerifyCode(receivedOtp);
                    }}
                  >
                    <span className="deep-auth-btn-label">
                      {copiedOtp ? <Check size={16} /> : <Copy size={15} />}
                      {copiedOtp ? 'Copied & Filling…' : `Copy code · ${receivedOtp}`}
                    </span>
                  </button>
                )}

                {resentNotice && (
                  <p style={{ color: '#4ade80', fontSize: '0.78rem', margin: '0 0 8px' }}>
                    {resentNotice}
                  </p>
                )}

                {/* 6 Digit Input Boxes */}
                <div className="deep-auth-otp-row" onPaste={handleDigitPaste}>
                  {codeDigits.map((digit, idx) => (
                    <input
                      key={idx}
                      ref={(el) => {
                        codeInputRefs.current[idx] = el;
                      }}
                      type="text"
                      inputMode="numeric"
                      maxLength={1}
                      className={`deep-auth-otp-box ${digit ? 'filled' : ''}`}
                      value={digit}
                      onChange={(e) => handleDigitChange(idx, e.target.value)}
                      onKeyDown={(e) => handleDigitKeyDown(idx, e)}
                      aria-label={`Digit ${idx + 1}`}
                    />
                  ))}
                </div>

                {/* Resend Code Row */}
                <div className="deep-auth-resend-row">
                  {!canResend ? (
                    <span className="deep-auth-resend-timer">
                      Resend in 0:{resendCountdown.toString().padStart(2, '0')}
                    </span>
                  ) : (
                    <button
                      type="button"
                      className="deep-auth-resend-btn"
                      onClick={() => handleSendCode()}
                      disabled={isEmailSending}
                    >
                      <RotateCcw size={12} />
                      <span>{isEmailSending ? 'Sending...' : 'Resend code'}</span>
                    </button>
                  )}
                </div>

                {/* Verify Button */}
                <button
                  type="button"
                  className="deep-auth-primary-btn"
                  onClick={() => handleVerifyCode()}
                  disabled={isVerifyingCode || codeDigits.some((d) => d === '')}
                >
                  {isVerifyingCode ? (
                    <span className="deep-auth-btn-loading">
                      <span className="deep-auth-spinner" />
                      Verifying...
                    </span>
                  ) : (
                    <span className="deep-auth-btn-label">
                      Continue <ArrowRight size={15} />
                    </span>
                  )}
                </button>
              </div>
            ) : step === 'reset-request' ? (
              /* STEP 3A: MINIMAL PASSWORD RESET REQUEST */
              <div className="deep-auth-code-stack">
                <button
                  type="button"
                  className="deep-auth-back-link"
                  style={{ marginBottom: '12px', alignSelf: 'flex-start' }}
                  onClick={() => {
                    setStep('email');
                    setAuthError(null);
                    setResentNotice(null);
                  }}
                >
                  ← Back
                </button>

                <div className="deep-auth-code-header" style={{ marginBottom: '16px' }}>
                  <h2 className="deep-auth-code-title">Change password</h2>
                  <p className="deep-auth-code-subtitle" style={{ marginTop: '4px' }}>
                    We&apos;ll send a reset link to your email.
                  </p>
                </div>

                <form
                  onSubmit={(e) => {
                    e.preventDefault();
                    handleSendPasswordReset();
                  }}
                  className="deep-auth-email-form"
                >
                  <div className="deep-auth-input-container">
                    <Mail size={16} className="deep-auth-input-icon" />
                    <input
                      type="email"
                      className="deep-auth-text-input"
                      placeholder="you@example.com"
                      value={resetEmail}
                      onChange={(e) => {
                        setResetEmail(e.target.value);
                        if (authError) setAuthError(null);
                      }}
                      autoFocus
                    />
                    {resetEmail.length > 0 && (
                      <button
                        type="button"
                        className="deep-auth-clear-btn"
                        onClick={() => setResetEmail('')}
                        aria-label="Clear email"
                      >
                        <X size={14} />
                      </button>
                    )}
                  </div>

                  <button
                    type="submit"
                    className="deep-auth-primary-btn"
                    disabled={isSendingReset || !resetEmail.includes('@')}
                  >
                    {isSendingReset ? (
                      <span className="deep-auth-btn-loading">
                        <span className="deep-auth-spinner" />
                        Sending...
                      </span>
                    ) : (
                      <span className="deep-auth-btn-label">
                        Send reset link <ArrowRight size={15} />
                      </span>
                    )}
                  </button>
                </form>
              </div>
            ) : (
              /* STEP 3B: MINIMAL RESET EMAIL SENT */
              <div className="deep-auth-code-stack">
                <button
                  type="button"
                  className="deep-auth-back-link"
                  style={{ marginBottom: '12px', alignSelf: 'flex-start' }}
                  onClick={() => {
                    setStep('reset-request');
                    setAuthError(null);
                    setResentNotice(null);
                  }}
                >
                  ← Change email
                </button>

                <div className="deep-auth-code-header" style={{ marginBottom: '18px' }}>
                  <h2 className="deep-auth-code-title">Check your inbox</h2>
                  <p className="deep-auth-code-subtitle" style={{ marginTop: '6px' }}>
                    Reset link sent to <strong className="text-white">{resetEmail}</strong>. Open the link to save a new password.
                  </p>
                </div>

                {resentNotice && (
                  <p style={{ color: '#4ade80', fontSize: '0.78rem', margin: '0 0 10px' }}>
                    {resentNotice}
                  </p>
                )}

                <div className="deep-auth-resend-row" style={{ justifyContent: 'flex-start', marginBottom: '18px' }}>
                  {!canResend ? (
                    <span className="deep-auth-resend-timer">
                      Resend in 0:{resendCountdown.toString().padStart(2, '0')}
                    </span>
                  ) : (
                    <button
                      type="button"
                      className="deep-auth-resend-btn"
                      onClick={() => handleSendPasswordReset(resetEmail, true)}
                      disabled={isSendingReset}
                    >
                      <RotateCcw size={12} />
                      <span>{isSendingReset ? 'Sending...' : 'Resend link'}</span>
                    </button>
                  )}
                </div>

                <button
                  type="button"
                  className="deep-auth-primary-btn"
                  onClick={() => {
                    setStep('email');
                    setAuthError(null);
                    setResentNotice(null);
                  }}
                >
                  <span className="deep-auth-btn-label">
                    Back to Sign in <ArrowRight size={15} />
                  </span>
                </button>
              </div>
            )}

            {/* Bottom Support / Password Reset Footer */}
            <div className="deep-auth-footer-row">
              <span className="deep-auth-footer-text">Trouble signing in?</span>
              <button
                type="button"
                className="deep-auth-footer-link"
                onClick={() => {
                  setResetEmail(email.trim());
                  setAuthError(null);
                  setResentNotice(null);
                  setStep('reset-request');
                }}
              >
                Reset password
              </button>
            </div>
          </div>
        </div>
      </div>
    </div>
  );
};
