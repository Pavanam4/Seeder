import { initializeApp, getApps, type FirebaseApp } from 'firebase/app';
import {
  getAuth,
  GoogleAuthProvider,
  GithubAuthProvider,
  TwitterAuthProvider,
  signInWithPopup,
  signInWithRedirect,
  getRedirectResult,
  signInWithPhoneNumber,
  RecaptchaVerifier,
  signOut as fbSignOut,
  onAuthStateChanged,
  type Auth,
  type ConfirmationResult,
  type User,
} from 'firebase/auth';
import {
  getFirestore,
  doc,
  getDoc,
  setDoc,
  onSnapshot,
  serverTimestamp,
  type Firestore,
  type Unsubscribe,
} from 'firebase/firestore';
import type { Playlist, MusicTrack, PlaybackSession, UserProfile } from '../types';
import { fetchUserFromSupabaseResult, upsertUserToSupabase } from './supabase';

export type { ConfirmationResult };

export interface FirebaseClientConfig {
  apiKey: string;
  authDomain: string;
  projectId: string;
  storageBucket?: string;
  messagingSenderId?: string;
  appId: string;
}

const FIREBASE_CONFIG_STORAGE_KEY = 'seeder_firebase_config_v1';
const DEVICE_ID_KEY = 'seeder_device_client_id';

/**
 * Generate or retrieve persistent local device ID to differentiate devices during sync
 */
export function getDeviceId(): string {
  try {
    let id = localStorage.getItem(DEVICE_ID_KEY);
    if (!id) {
      id = `dev_${Math.random().toString(36).substring(2, 9)}_${Date.now().toString(36)}`;
      localStorage.setItem(DEVICE_ID_KEY, id);
    }
    return id;
  } catch {
    return 'dev_unknown';
  }
}

/**
 * Get device friendly name (e.g. "Windows Chrome", "Mac Safari", "Mobile Device")
 */
export function getDeviceName(): string {
  if (typeof navigator === 'undefined') return 'Desktop Browser';
  const ua = navigator.userAgent;
  if (/android/i.test(ua)) return 'Android Device';
  if (/iPad|iPhone|iPod/.test(ua)) return 'iOS Device';
  if (/Macintosh/i.test(ua)) return 'macOS App';
  if (/Windows/i.test(ua)) return 'Windows Desktop';
  return 'Web Client';
}

/**
 * Load Firebase configuration from environment variables or custom localStorage override
 */
export function getFirebaseConfig(): FirebaseClientConfig | null {
  try {
    // 1. Check custom saved configuration in browser storage
    const saved = localStorage.getItem(FIREBASE_CONFIG_STORAGE_KEY);
    if (saved) {
      const parsed = JSON.parse(saved);
      if (parsed.apiKey && parsed.projectId && parsed.appId) {
        return parsed;
      }
    }
  } catch {}

  // 2. Check Vite environment variables
  const apiKey = import.meta.env.VITE_FIREBASE_API_KEY;
  const authDomain = import.meta.env.VITE_FIREBASE_AUTH_DOMAIN;
  const projectId = import.meta.env.VITE_FIREBASE_PROJECT_ID;
  const storageBucket = import.meta.env.VITE_FIREBASE_STORAGE_BUCKET;
  const messagingSenderId = import.meta.env.VITE_FIREBASE_MESSAGING_SENDER_ID;
  const appId = import.meta.env.VITE_FIREBASE_APP_ID;

  if (apiKey && projectId && appId) {
    return {
      apiKey,
      authDomain: authDomain || `${projectId}.firebaseapp.com`,
      projectId,
      storageBucket: storageBucket || `${projectId}.firebasestorage.app`,
      messagingSenderId: messagingSenderId || '127738399876',
      appId,
    };
  }

  // 3. Default to configured PlayMusic Firebase app
  return {
    apiKey: 'AIzaSyBiZwzcE6V5HV_GZXX5VU_Vgx4E0kIKnZc',
    authDomain: 'playmusic-1bcca.firebaseapp.com',
    projectId: 'playmusic-1bcca',
    storageBucket: 'playmusic-1bcca.firebasestorage.app',
    messagingSenderId: '127738399876',
    appId: '1:127738399876:web:07f28a679f7d3af82486d1',
  };
}

export function saveFirebaseConfig(config: FirebaseClientConfig): void {
  localStorage.setItem(FIREBASE_CONFIG_STORAGE_KEY, JSON.stringify(config));
  // Reload page to re-initialize Firebase instances cleanly
  window.location.reload();
}

export function clearFirebaseConfig(): void {
  localStorage.removeItem(FIREBASE_CONFIG_STORAGE_KEY);
  window.location.reload();
}

export function isFirebaseConfigured(): boolean {
  return getFirebaseConfig() !== null;
}

// Singletons
let firebaseApp: FirebaseApp | null = null;
let firebaseAuth: Auth | null = null;
let firebaseDb: Firestore | null = null;

export function getFirebaseServices(): {
  app: FirebaseApp | null;
  auth: Auth | null;
  db: Firestore | null;
} {
  const config = getFirebaseConfig();
  if (!config) {
    return { app: null, auth: null, db: null };
  }

  if (!firebaseApp) {
    const existing = getApps();
    if (existing.length > 0) {
      firebaseApp = existing[0];
    } else {
      firebaseApp = initializeApp(config);
    }
    firebaseAuth = getAuth(firebaseApp);
    firebaseDb = getFirestore(firebaseApp);
  }

  return { app: firebaseApp, auth: firebaseAuth, db: firebaseDb };
}

export async function getCurrentFirebaseIdToken(): Promise<string | null> {
  try {
    const { auth } = getFirebaseServices();
    if (auth) {
      if (typeof (auth as any).authStateReady === 'function') {
        await (auth as any).authStateReady();
      }
      if (auth.currentUser) {
        return await auth.currentUser.getIdToken();
      }
    }
  } catch {}
  try {
    const webSessionToken = localStorage.getItem('seeder_web_session_token');
    if (webSessionToken && webSessionToken.startsWith('seeder_st.')) {
      return webSessionToken;
    }
  } catch {}
  return null;
}

/**
 * Sanitize object for Firestore to avoid "Unsupported field value: undefined" errors
 */
export function sanitizeForFirestore<T>(obj: T): T {
  if (obj === undefined) return null as any;
  if (obj === null || typeof obj !== 'object') return obj;
  if (Array.isArray(obj)) return (obj as any[]).map(sanitizeForFirestore) as any;
  const clean: Record<string, any> = {};
  for (const [key, val] of Object.entries(obj as any)) {
    if (val !== undefined) {
      clean[key] = sanitizeForFirestore(val);
    }
  }
  return clean as T;
}

/**
 * Convert Firebase User into Seeder UserProfile
 */
export function formatFirebaseUser(user: User): UserProfile {
  const isGoogle = user.providerData.some((p) => p.providerId === 'google.com');
  const isGithub = user.providerData.some((p) => p.providerId === 'github.com');
  const isTwitter = user.providerData.some((p) => p.providerId === 'twitter.com');
  const isPhone = user.providerData.some((p) => p.providerId === 'phone') || !!user.phoneNumber;

  // Canonicalize user ID across Google, Phone, and external auth providers
  const canonicalId = user.email
    ? `google:${user.email.toLowerCase()}`
    : user.phoneNumber
    ? `phone:${user.phoneNumber}`
    : user.uid;

  const profile: UserProfile = {
    id: canonicalId,
    displayName: user.displayName || (user.phoneNumber ? `Listener ${user.phoneNumber.slice(-4)}` : 'Listener'),
    photoUrl: user.photoURL || `https://api.dicebear.com/7.x/initials/svg?seed=${encodeURIComponent(user.displayName || canonicalId)}`,
    provider: isGithub ? 'github' : isTwitter ? 'twitter' : isGoogle ? 'google' : isPhone ? 'phone' : 'guest',
    createdAt: user.metadata.creationTime || new Date().toISOString(),
  };

  if (user.email) profile.email = user.email;
  if (user.phoneNumber) profile.phoneNumber = user.phoneNumber;
  const screenName = (user as any)?.reloadUserInfo?.screenName;
  if (screenName) {
    profile.username = `@${screenName}`;
  } else if (user.displayName) {
    profile.username = `@${user.displayName.toLowerCase().replace(/\s+/g, '_')}`;
  }

  return profile;
}

/**
 * Safe Promise wrapper with timeout so Firestore calls NEVER hang indefinitely
 */
export function withTimeout<T>(promise: Promise<T>, timeoutMs: number = 8000, fallback: T): Promise<T> {
  return Promise.race([
    promise,
    new Promise<T>((resolve) => setTimeout(() => resolve(fallback), timeoutMs)),
  ]);
}

/**
 * Real GitHub Sign-In with Firebase
 */
export async function signInWithGithubFirebase(): Promise<{
  success: boolean;
  user?: UserProfile;
  error?: string;
}> {
  const { auth, db } = getFirebaseServices();
  if (!auth) {
    return { success: false, error: 'Firebase is not yet configured. Please set your Firebase credentials.' };
  }

  try {
    const provider = new GithubAuthProvider();
    provider.addScope('read:user');
    provider.addScope('user:email');
    const cred = await signInWithPopup(auth, provider);
    const profile = formatFirebaseUser(cred.user);

    // Initialize/update profile in Supabase non-blocking in background
    upsertUserToSupabase(profile.id, { profile }).catch((err) =>
      console.warn('[Supabase] Non-blocking profile init:', err)
    );

    return { success: true, user: profile };
  } catch (err: any) {
    console.error('[Firebase Auth] GitHub Sign-In Error:', err);
    if (err.code === 'auth/popup-closed-by-user') {
      return { success: false, error: 'Sign-in window closed before completion.' };
    }
    if (err.code === 'auth/unauthorized-domain') {
      return {
        success: false,
        error: 'Authorized domain error: Add "localhost" to your Firebase Console -> Authentication -> Settings -> Authorized Domains.',
      };
    }
    return { success: false, error: err.message || 'GitHub Sign-In failed.' };
  }
}

/**
 * Real Google Sign-In with Firebase
 */
export async function signInWithGoogleFirebase(useRedirectIfMobile = false): Promise<{
  success: boolean;
  user?: UserProfile;
  redirecting?: boolean;
  error?: string;
}> {
  const { auth, db } = getFirebaseServices();
  if (!auth) {
    return { success: false, error: 'Firebase is not yet configured. Please set your Firebase credentials.' };
  }

  const provider = new GoogleAuthProvider();
  provider.setCustomParameters({ prompt: 'select_account' });

  // On mobile browsers, popup blockers often aggressively block popups.
  // If requested or if popup fails, we can smoothly use signInWithRedirect.
  try {
    const cred = await signInWithPopup(auth, provider);
    const profile = formatFirebaseUser(cred.user);

    // Initialize/update profile in Supabase non-blocking in background
    upsertUserToSupabase(profile.id, { profile }).catch((err) =>
      console.warn('[Supabase] Non-blocking profile init:', err)
    );

    return { success: true, user: profile };
  } catch (err: any) {
    console.error('[Firebase Auth] Google Sign-In Error:', err);
    if (err.code === 'auth/popup-blocked' && useRedirectIfMobile) {
      try {
        console.log('[Firebase Auth] Popup blocked on mobile, switching to native redirect...');
        await signInWithRedirect(auth, provider);
        return { success: false, redirecting: true };
      } catch (redirectErr: any) {
        return { success: false, error: redirectErr.message || 'Redirect failed.' };
      }
    }
    if (err.code === 'auth/popup-closed-by-user') {
      return { success: false, error: 'Sign-in window closed before completion.' };
    }
    if (err.code === 'auth/unauthorized-domain') {
      return {
        success: false,
        error: 'Authorized domain error: Add "localhost" to your Firebase Console -> Authentication -> Settings -> Authorized Domains.',
      };
    }
    return { success: false, error: err.message || 'Google Sign-In failed.' };
  }
}

/**
 * Check if the user is returning from a Google signInWithRedirect flow
 */
export async function checkGoogleRedirectResult(): Promise<{
  success: boolean;
  user?: UserProfile;
  error?: string;
}> {
  const { auth, db } = getFirebaseServices();
  if (!auth) return { success: false };

  try {
    const cred = await getRedirectResult(auth);
    if (!cred || !cred.user) {
      return { success: false };
    }
    const profile = formatFirebaseUser(cred.user);
    upsertUserToSupabase(profile.id, { profile }).catch((err) =>
      console.warn('[Supabase] Non-blocking redirect profile init:', err)
    );
    return { success: true, user: profile };
  } catch (err: any) {
    console.error('[Firebase Auth] Redirect Result Error:', err);
    return { success: false, error: err.message };
  }
}

/**
 * Real X (Twitter) Sign-In with Firebase
 */
export async function signInWithTwitterFirebase(): Promise<{
  success: boolean;
  user?: UserProfile;
  error?: string;
}> {
  const { auth, db } = getFirebaseServices();
  if (!auth) {
    return { success: false, error: 'Firebase is not yet configured. Please set your Firebase credentials.' };
  }

  try {
    const provider = new TwitterAuthProvider();
    const cred = await signInWithPopup(auth, provider);
    const profile = formatFirebaseUser(cred.user);

    // Initialize/update profile in Supabase non-blocking in background
    upsertUserToSupabase(profile.id, { profile }).catch((err) =>
      console.warn('[Supabase] Non-blocking profile init:', err)
    );

    return { success: true, user: profile };
  } catch (err: any) {
    console.error('[Firebase Auth] X (Twitter) Sign-In Error:', err);
    if (err.code === 'auth/popup-closed-by-user') {
      return { success: false, error: 'Sign-in window closed before completion.' };
    }
    if (err.code === 'auth/unauthorized-domain') {
      return {
        success: false,
        error: 'Authorized domain error: Add "localhost" to your Firebase Console -> Authentication -> Settings -> Authorized Domains.',
      };
    }
    return { success: false, error: err.message || 'X (Twitter) Sign-In failed.' };
  }
}

/**
 * Setup Invisible or Visible reCAPTCHA Verifier for Phone Auth
 */
let activeRecaptchaVerifier: RecaptchaVerifier | null = null;

export function setupPhoneRecaptcha(containerId: string): RecaptchaVerifier | null {
  const { auth } = getFirebaseServices();
  if (!auth) return null;

  try {
    if (activeRecaptchaVerifier) {
      activeRecaptchaVerifier.clear();
      activeRecaptchaVerifier = null;
    }
    activeRecaptchaVerifier = new RecaptchaVerifier(auth, containerId, {
      size: 'invisible',
      callback: () => {
        // reCAPTCHA solved - will allow signInWithPhoneNumber
      },
      'expired-callback': () => {
        console.warn('reCAPTCHA expired. Resetting verifier.');
      },
    });
    return activeRecaptchaVerifier;
  } catch (err) {
    console.error('[Firebase Auth] Error setting up reCAPTCHA:', err);
    return null;
  }
}

/**
 * Send Real SMS Verification Code using Firebase Phone Auth
 */
export async function sendPhoneOtpFirebase(
  phoneNumber: string,
  containerId: string = 'recaptcha-container'
): Promise<{
  success: boolean;
  confirmationResult?: ConfirmationResult;
  error?: string;
}> {
  const { auth } = getFirebaseServices();
  if (!auth) {
    return { success: false, error: 'Firebase is not yet configured.' };
  }

  try {
    const verifier = setupPhoneRecaptcha(containerId);
    if (!verifier) {
      return { success: false, error: 'Failed to initialize phone verification security check.' };
    }

    const confirmationResult = await signInWithPhoneNumber(auth, phoneNumber, verifier);
    return { success: true, confirmationResult };
  } catch (err: any) {
    console.error('[Firebase Auth] Phone OTP Send Error:', err);
    if (activeRecaptchaVerifier) {
      activeRecaptchaVerifier.clear();
      activeRecaptchaVerifier = null;
    }
    if (err.code === 'auth/invalid-phone-number') {
      return { success: false, error: 'The provided phone number is invalid. Ensure country code is included (e.g. +91XXXXXXXXXX).' };
    }
    if (err.code === 'auth/quota-exceeded') {
      return { success: false, error: 'SMS quota exceeded for today. Please try again later or use Google Sign-In.' };
    }
    return { success: false, error: err.message || 'Could not send SMS verification code.' };
  }
}

/**
 * Verify SMS OTP and complete Phone Authentication
 */
export async function verifyPhoneOtpFirebase(
  confirmationResult: ConfirmationResult,
  otpCode: string
): Promise<{
  success: boolean;
  user?: UserProfile;
  error?: string;
}> {
  const { db } = getFirebaseServices();
  try {
    const cred = await confirmationResult.confirm(otpCode);
    const profile = formatFirebaseUser(cred.user);

    upsertUserToSupabase(profile.id, { profile }).catch(() => {});

    return { success: true, user: profile };
  } catch (err: any) {
    console.error('[Firebase Auth] Phone Verification Error:', err);
    if (err.code === 'auth/invalid-verification-code') {
      return { success: false, error: 'Invalid verification code. Please check the SMS and re-enter.' };
    }
    if (err.code === 'auth/code-expired') {
      return { success: false, error: 'Verification code has expired. Please request a new code.' };
    }
    return { success: false, error: err.message || 'Verification failed.' };
  }
}

/**
 * Sign out of Firebase
 */
export async function signOutFirebase(): Promise<void> {
  const { auth } = getFirebaseServices();
  if (auth) {
    await fbSignOut(auth);
  }
}

/**
 * Listen to Firebase Auth state changes
 */
export function onAuthStateSubscription(
  callback: (user: UserProfile | null) => void
): Unsubscribe | null {
  const { auth } = getFirebaseServices();
  if (!auth) return null;

  return onAuthStateChanged(auth, (user) => {
    if (user) {
      callback(formatFirebaseUser(user));
    } else {
      callback(null);
    }
  });
}

/* ==========================================================================
   REAL-TIME CLOUD FIRESTORE SYNCHRONIZATION
   (LIKES, PLAYLISTS, LISTENING HISTORY, ALGORITHM PREFERENCES & PLAYBACK ACROSS ALL DEVICES)
   ========================================================================== */

export interface CloudUserData {
  profile?: UserProfile;
  playlists: Playlist[];
  likedTracks: MusicTrack[];
  recentTracks?: MusicTrack[];
  pinnedPlaylistIds?: string[];
  musicLanguage?: string;
  theme?: string;
  playbackSession?: PlaybackSession | null;
  updatedAt?: any;
}

/**
 * Push full user account state (library, likes, listening history, language, pinned items) to Cloud Firestore
 */
export async function syncUserDataToFirestore(
  uid: string,
  data: {
    playlists?: Playlist[];
    likedTracks?: MusicTrack[];
    recentTracks?: MusicTrack[];
    pinnedPlaylistIds?: string[];
    musicLanguage?: string;
    theme?: string;
    playbackSession?: PlaybackSession | null;
  }
): Promise<boolean> {
  const { db } = getFirebaseServices();
  if (!uid) return false;

  try {
    const payload: Parameters<typeof upsertUserToSupabase>[1] = {};
    if (data.playlists !== undefined) payload.playlists = data.playlists;
    if (data.likedTracks !== undefined) payload.likedTracks = data.likedTracks;
    if (data.recentTracks !== undefined) payload.recentTracks = data.recentTracks.slice(0, 50);
    if (data.pinnedPlaylistIds !== undefined) payload.pinnedPlaylistIds = data.pinnedPlaylistIds;
    if (data.musicLanguage !== undefined) payload.musicLanguage = data.musicLanguage;
    if (data.theme !== undefined) payload.theme = data.theme;
    if (data.playbackSession !== undefined) {
      payload.playbackSession = data.playbackSession
        ? {
            ...data.playbackSession,
            deviceId: getDeviceId(),
            deviceName: getDeviceName(),
            savedAt: Date.now(),
          }
        : null;
    }

    return await upsertUserToSupabase(uid, payload);
  } catch (err: any) {
    console.warn('[Supabase Sync] Failed to sync user data:', err);
    return false;
  }
}

/**
 * Backward-compatible helper to push library to Cloud
 */
export async function syncLibraryToFirestore(
  uid: string,
  playlists: Playlist[],
  likedTracks: MusicTrack[]
): Promise<boolean> {
  return syncUserDataToFirestore(uid, { playlists, likedTracks });
}

/**
 * Push Continuous Playback Session to Supabase
 * Allows another device (phone, laptop, second browser) to pick up playback seamlessly
 */
export async function syncPlaybackSessionToFirestore(
  uid: string,
  session: PlaybackSession
): Promise<boolean> {
  if (!uid || !session?.track?.id) return false;

  try {
    const enrichedSession: PlaybackSession = {
      ...session,
      deviceId: getDeviceId(),
      deviceName: getDeviceName(),
      savedAt: Date.now(),
    };

    return await upsertUserToSupabase(uid, { playbackSession: enrichedSession });
  } catch (err) {
    console.warn('[Supabase Sync] Failed to sync playback session:', err);
    return false;
  }
}

/**
 * Fetch user data from Supabase first; if missing, check legacy Firestore once and migrate to Supabase.
 */
export async function fetchUserDataFromFirestore(uid: string): Promise<CloudUserData | null> {
  if (!uid) return null;

  try {
    const supaResult = await fetchUserFromSupabaseResult(uid);
    if (!supaResult.reachedCloud) {
      return null;
    }
    const supa = supaResult.data;
    if (supa) {
      return {
        profile: supa.profile,
        playlists: Array.isArray(supa.playlists) ? supa.playlists : [],
        likedTracks: Array.isArray(supa.likedTracks) ? supa.likedTracks : [],
        recentTracks: Array.isArray(supa.recentTracks) ? supa.recentTracks : [],
        pinnedPlaylistIds: Array.isArray(supa.pinnedPlaylistIds) ? supa.pinnedPlaylistIds : [],
        musicLanguage: typeof supa.musicLanguage === 'string' ? supa.musicLanguage : 'all',
        theme: typeof supa.theme === 'string' ? supa.theme : 'noir',
        playbackSession: supa.playbackSession || null,
        updatedAt: supa.updatedAt,
      };
    }
  } catch (err) {
    console.warn('[Supabase Sync] Failed to fetch user data:', err);
    return null;
  }

  // Legacy one-time fallback to Firebase Firestore for pre-migration users
  const { db } = getFirebaseServices();
  if (!db) return null;

  try {
    const userDocRef = doc(db, 'users', uid);
    const snap = await withTimeout(getDoc(userDocRef), 4000, null);
    if (!snap || !snap.exists()) return null;

    const data = snap.data();
    const migrated: CloudUserData = {
      profile: data.profile,
      playlists: Array.isArray(data.playlists) ? data.playlists : [],
      likedTracks: Array.isArray(data.likedTracks) ? data.likedTracks : [],
      recentTracks: Array.isArray(data.recentTracks) ? data.recentTracks : [],
      pinnedPlaylistIds: Array.isArray(data.pinnedPlaylistIds) ? data.pinnedPlaylistIds : [],
      musicLanguage: typeof data.musicLanguage === 'string' ? data.musicLanguage : 'all',
      theme: typeof data.theme === 'string' ? data.theme : 'noir',
      playbackSession: data.playbackSession || null,
      updatedAt: data.updatedAt,
    };

    // Copy legacy user data into Supabase so future reads never hit Firestore
    upsertUserToSupabase(uid, {
      profile: migrated.profile,
      playlists: migrated.playlists,
      likedTracks: migrated.likedTracks,
      recentTracks: migrated.recentTracks,
      pinnedPlaylistIds: migrated.pinnedPlaylistIds,
      musicLanguage: migrated.musicLanguage,
      theme: migrated.theme,
      playbackSession: migrated.playbackSession,
    }).catch(() => {});

    return migrated;
  } catch (err: any) {
    console.warn('[Firestore Legacy Fallback] Failed to fetch user data:', err);
    return null;
  }
}

/**
 * Hydrate user cloud data from Supabase (with one-time Firestore legacy fallback)
 * without opening a Firestore onSnapshot listener.
 */
export function subscribeToUserCloudData(
  uid: string,
  onData: (data: CloudUserData) => void
): Unsubscribe | null {
  if (!uid) return null;

  let cancelled = false;
  fetchUserDataFromFirestore(uid)
    .then((data) => {
      if (!cancelled && data) {
        onData(data);
      }
    })
    .catch((err) => {
      console.warn('[Cloud Sync] Initial hydration error:', err);
    });

  return () => {
    cancelled = true;
  };
}

/**
 * Send Firebase Password Reset email via Identity Toolkit REST API
 */
export async function sendPasswordResetEmailFirebase(rawEmail: string): Promise<{
  success: boolean;
  error?: string;
}> {
  const email = rawEmail.trim().toLowerCase();
  if (!email || !email.includes('@') || !email.includes('.')) {
    return { success: false, error: 'Please enter a valid email address.' };
  }

  const cfg = getFirebaseConfig();
  const apiKey = cfg?.apiKey;
  if (!apiKey) {
    return { success: false, error: 'Authentication service is not configured.' };
  }

  const postReset = async (includeContinueUrl: boolean) => {
    const body: Record<string, string> = {
      requestType: 'PASSWORD_RESET',
      email,
    };
    if (includeContinueUrl && typeof window !== 'undefined' && window.location?.origin) {
      body.continueUrl = window.location.origin;
    }
    return fetch(
      `https://identitytoolkit.googleapis.com/v1/accounts:sendOobCode?key=${encodeURIComponent(apiKey)}`,
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify(body),
      }
    );
  };

  try {
    let res = await postReset(true);
    let data = await res.json().catch(() => ({}));
    if (!res.ok) {
      const msg = String(data?.error?.message || '');
      if (msg.includes('UNAUTHORIZED_DOMAIN') || msg.includes('INVALID_CONTINUE_URI')) {
        res = await postReset(false);
        data = await res.json().catch(() => ({}));
      }
    }

    if (res.ok) {
      return { success: true };
    }

    const err = String(data?.error?.message || '');
    if (err.includes('EMAIL_NOT_FOUND')) {
      return { success: false, error: 'No account found with this email address.' };
    }
    if (err.includes('INVALID_EMAIL')) {
      return { success: false, error: 'Please enter a valid email address.' };
    }
    if (err.includes('RESET_PASSWORD_EXCEED_LIMIT') || err.includes('TOO_MANY_ATTEMPTS')) {
      return { success: false, error: 'Too many reset requests. Please wait a few minutes and try again.' };
    }
    return { success: false, error: 'Could not send password reset email. Please try again.' };
  } catch {
    return { success: false, error: 'Network error. Please check your connection and try again.' };
  }
}
