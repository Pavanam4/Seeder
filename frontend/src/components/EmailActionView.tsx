import React, { useEffect, useState } from 'react';
import { Check, AlertCircle, Loader2, ArrowRight, Disc3 } from 'lucide-react';
import { getFirebaseConfig } from '../services/firebase';

interface EmailActionViewProps {
  mode: string;
  oobCode: string;
}

export const EmailActionView: React.FC<EmailActionViewProps> = ({
  mode,
  oobCode,
}) => {
  const [status, setStatus] = useState<'loading' | 'success' | 'error'>('loading');
  const [message, setMessage] = useState<string>('Confirming your email address…');

  useEffect(() => {
    let cancelled = false;

    const runAction = async () => {
      if (mode !== 'verifyEmail' || !oobCode) {
        if (!cancelled) {
          setStatus('error');
          setMessage('This verification link is invalid or incomplete.');
        }
        return;
      }

      try {
        const cfg = getFirebaseConfig();
        const apiKey = cfg?.apiKey;
        if (!apiKey) {
          if (!cancelled) {
            setStatus('error');
            setMessage('Verification service is not configured.');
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
          setStatus('success');
          setMessage(
            data?.email
              ? `${data.email} is confirmed. Return to the Seeder app and tap Continue.`
              : 'Your email is confirmed. Return to the Seeder app and tap Continue.'
          );
        } else {
          const err = String(data?.error?.message || '');
          setStatus('error');
          if (err.includes('EXPIRED_OOB_CODE')) {
            setMessage('This link has expired. Request a new verification email in the app.');
          } else if (err.includes('INVALID_OOB_CODE')) {
            setMessage('This link was already used or is no longer valid.');
          } else {
            setMessage('Could not verify your email. Please request a new link in the app.');
          }
        }
      } catch {
        if (!cancelled) {
          setStatus('error');
          setMessage('Network error. Please check your connection and try again.');
        }
      }
    };

    runAction();
    return () => {
      cancelled = true;
    };
  }, [mode, oobCode]);

  const handleOpenApp = () => {
    window.location.href = '/';
  };

  return (
    <div
      style={{
        minHeight: '100vh',
        width: '100%',
        background: '#0A0A10',
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'center',
        padding: '24px',
        position: 'relative',
        overflow: 'hidden',
        fontFamily: 'Inter, -apple-system, BlinkMacSystemFont, sans-serif',
      }}
    >
      {/* Ambient Cyber Violet radial glow */}
      <div
        style={{
          position: 'fixed',
          top: '-180px',
          left: '50%',
          transform: 'translateX(-50%)',
          width: '620px',
          height: '440px',
          background:
            status === 'success'
              ? 'radial-gradient(ellipse at center, rgba(29, 185, 84, 0.18), transparent 68%)'
              : status === 'error'
              ? 'radial-gradient(ellipse at center, rgba(239, 68, 68, 0.16), transparent 68%)'
              : 'radial-gradient(ellipse at center, rgba(139, 92, 246, 0.24), transparent 68%)',
          pointerEvents: 'none',
        }}
      />

      <div
        style={{
          width: '100%',
          maxWidth: '410px',
          background: '#14131E',
          borderRadius: '28px',
          border: '1px solid rgba(255, 255, 255, 0.08)',
          padding: '36px 28px 30px',
          textAlign: 'center',
          position: 'relative',
          boxShadow: '0 28px 80px rgba(0, 0, 0, 0.55)',
        }}
      >
        {/* Minimal Brand Mark */}
        <div
          style={{
            display: 'inline-flex',
            alignItems: 'center',
            gap: '8px',
            marginBottom: '26px',
            opacity: 0.9,
          }}
        >
          <Disc3 size={18} color="#A78BFA" />
          <span
            style={{
              color: '#FFFFFF',
              fontSize: '14px',
              fontWeight: 800,
              letterSpacing: '-0.02em',
            }}
          >
            Seeder
          </span>
        </div>

        {/* Status Icon Ring */}
        <div
          style={{
            width: '68px',
            height: '68px',
            margin: '0 auto 22px',
            borderRadius: '999px',
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'center',
            background:
              status === 'success'
                ? 'rgba(29, 185, 84, 0.15)'
                : status === 'error'
                ? 'rgba(239, 68, 68, 0.14)'
                : 'rgba(139, 92, 246, 0.16)',
            border:
              status === 'success'
                ? '1px solid rgba(29, 185, 84, 0.32)'
                : status === 'error'
                ? '1px solid rgba(239, 68, 68, 0.3)'
                : '1px solid rgba(167, 139, 250, 0.3)',
          }}
        >
          {status === 'loading' && (
            <Loader2
              size={30}
              color="#A78BFA"
              style={{ animation: 'spin 1s linear infinite' }}
            />
          )}
          {status === 'success' && <Check size={32} color="#1DB954" strokeWidth={2.6} />}
          {status === 'error' && <AlertCircle size={30} color="#F87171" />}
        </div>

        {/* Heading */}
        <h1
          style={{
            margin: '0 0 8px',
            color: '#FFFFFF',
            fontSize: '25px',
            fontWeight: 800,
            letterSpacing: '-0.03em',
          }}
        >
          {status === 'loading'
            ? 'Verifying email'
            : status === 'success'
            ? 'Email verified'
            : 'Link expired'}
        </h1>

        <p
          style={{
            margin: '0 0 28px',
            color: '#A1A1AA',
            fontSize: '14px',
            lineHeight: 1.55,
          }}
        >
          {message}
        </p>

        {/* Action Button */}
        <button
          type="button"
          onClick={handleOpenApp}
          style={{
            width: '100%',
            height: '50px',
            borderRadius: '999px',
            border: 'none',
            background: '#FFFFFF',
            color: '#0A0A10',
            fontSize: '14.5px',
            fontWeight: 800,
            letterSpacing: '-0.01em',
            cursor: 'pointer',
            display: 'inline-flex',
            alignItems: 'center',
            justifyContent: 'center',
            gap: '8px',
          }}
        >
          Open Seeder Web
          <ArrowRight size={16} />
        </button>
      </div>

      <style>{`@keyframes spin { to { transform: rotate(360deg); } }`}</style>
    </div>
  );
};
