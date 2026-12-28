// Minimalistic, email-client-safe HTML templates for Seeder OTP & Password Reset mails.

function escapeHtml(value) {
  return String(value || '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&#39;');
}

function buildOtpEmailTemplate({
  otp,
  toEmail,
  purpose = 'signin',
  expiresMinutes = 10,
}) {
  const cleanOtp = String(otp || '').trim();
  const safeOtp = escapeHtml(cleanOtp);
  const safeEmail = escapeHtml(toEmail);
  const isReset = purpose === 'reset';

  const heading = isReset ? 'Reset code' : 'Your code';
  const intro = isReset
    ? `Enter this code in Seeder to reset the password for ${safeEmail}.`
    : `Enter this code in Seeder to sign in as ${safeEmail}.`;

  const copyFallbackUrl = `https://seeder-07.vercel.app/?copyOtp=${encodeURIComponent(cleanOtp)}`;

  const html = `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <meta name="color-scheme" content="dark" />
  <meta name="supported-color-schemes" content="dark" />
  <title>${escapeHtml(heading)} — Seeder</title>
</head>
<body style="margin:0;padding:0;background-color:#09090b;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;-webkit-font-smoothing:antialiased;color:#f4f1ea;">
  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="background-color:#09090b;width:100%;margin:0;padding:40px 16px;">
    <tr>
      <td align="center">
        <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="max-width:420px;background-color:#111115;border:1px solid #1f1f27;border-radius:20px;">
          <tr>
            <td style="padding:36px 30px 32px;">
              <!-- Minimal Brand Wordmark -->
              <div style="font-size:11px;font-weight:700;letter-spacing:2.4px;color:#71717a;text-transform:uppercase;margin-bottom:24px;">
                SEEDER
              </div>

              <!-- Heading & Subtext -->
              <h1 style="margin:0 0 8px;font-size:24px;line-height:1.2;font-weight:700;letter-spacing:-0.5px;color:#ffffff;">
                ${escapeHtml(heading)}
              </h1>
              <p style="margin:0 0 28px;font-size:14px;line-height:1.55;color:#8e8e98;">
                ${intro}
              </p>

              <!-- Quiet OTP Code Block -->
              <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="background-color:#17171d;border:1px solid #262630;border-radius:14px;margin-bottom:16px;">
                <tr>
                  <td align="center" style="padding:24px 16px;">
                    <span id="seeder-otp-code" style="font-family:ui-monospace,SFMono-Regular,Menlo,Monaco,Consolas,monospace;font-size:38px;font-weight:800;letter-spacing:10px;color:#ffffff;padding-left:10px;user-select:all;-webkit-user-select:all;display:inline-block;">${safeOtp}</span>
                  </td>
                </tr>
              </table>

              <!-- Big Copy Button (copies directly in browsers/previews, opens copy helper from stripped mail clients) -->
              <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="margin-bottom:26px;">
                <tr>
                  <td align="center">
                    <a id="seeder-copy-btn"
                       href="${escapeHtml(copyFallbackUrl)}"
                       onclick="event.preventDefault(); var c='${safeOtp}'; var b=this; var done=function(){b.textContent='Copied \u2713'; b.style.backgroundColor='#e4e4e7'; setTimeout(function(){b.textContent='Copy code'; b.style.backgroundColor='#ffffff';},1800);}; if(navigator.clipboard&&navigator.clipboard.writeText){navigator.clipboard.writeText(c).then(done).catch(done);}else{var t=document.createElement('textarea'); t.value=c; document.body.appendChild(t); t.select(); try{document.execCommand('copy');}catch(e){} document.body.removeChild(t); done();}"
                       style="display:block;width:100%;box-sizing:border-box;background-color:#ffffff;color:#09090b;text-decoration:none;font-size:15px;font-weight:700;line-height:52px;height:52px;border-radius:12px;text-align:center;">
                      Copy code
                    </a>
                  </td>
                </tr>
              </table>

              <!-- Minimal Footer -->
              <p style="margin:0;font-size:12px;line-height:1.5;color:#52525b;">
                Expires in ${expiresMinutes} minutes &middot; Ignore if you didn't request this.
              </p>
            </td>
          </tr>
        </table>
      </td>
    </tr>
  </table>
</body>
</html>`;

  const text = isReset
    ? `Your Seeder password reset code for ${toEmail} is ${cleanOtp}. Expires in ${expiresMinutes} minutes.`
    : `Your Seeder verification code for ${toEmail} is ${cleanOtp}. Expires in ${expiresMinutes} minutes.`;

  return {
    subject: isReset
      ? `${cleanOtp} is your Seeder reset code`
      : `${cleanOtp} is your Seeder code`,
    html,
    text,
  };
}

function buildPasswordResetEmailTemplate({ resetLink, toEmail }) {
  const safeUrl = escapeHtml(resetLink);
  const safeEmail = escapeHtml(toEmail);

  const html = `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <meta name="color-scheme" content="dark" />
  <meta name="supported-color-schemes" content="dark" />
  <title>Change password — Seeder</title>
</head>
<body style="margin:0;padding:0;background-color:#09090b;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,Helvetica,Arial,sans-serif;-webkit-font-smoothing:antialiased;color:#f4f1ea;">
  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="background-color:#09090b;width:100%;margin:0;padding:40px 16px;">
    <tr>
      <td align="center">
        <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="max-width:420px;background-color:#111115;border:1px solid #1f1f27;border-radius:20px;">
          <tr>
            <td style="padding:36px 30px 32px;">
              <div style="font-size:11px;font-weight:700;letter-spacing:2.4px;color:#71717a;text-transform:uppercase;margin-bottom:24px;">
                SEEDER
              </div>

              <h1 style="margin:0 0 8px;font-size:24px;line-height:1.2;font-weight:700;letter-spacing:-0.5px;color:#ffffff;">
                Change password
              </h1>
              <p style="margin:0 0 28px;font-size:14px;line-height:1.55;color:#8e8e98;">
                Reset the password for ${safeEmail}.
              </p>

              <table role="presentation" width="100%" cellpadding="0" cellspacing="0" border="0" style="margin-bottom:24px;">
                <tr>
                  <td align="center">
                    <a href="${safeUrl}" target="_blank" rel="noopener noreferrer" style="display:block;width:100%;box-sizing:border-box;background-color:#ffffff;color:#09090b;text-decoration:none;font-size:15px;font-weight:700;line-height:52px;height:52px;border-radius:12px;text-align:center;">
                      Set new password
                    </a>
                  </td>
                </tr>
              </table>

              <p style="margin:0;font-size:12px;line-height:1.5;color:#52525b;">
                Ignore this email if you didn't ask to change your password.
              </p>
            </td>
          </tr>
        </table>
      </td>
    </tr>
  </table>
</body>
</html>`;

  const text = `Change your Seeder password for ${toEmail}: ${resetLink}`;
  return {
    subject: 'Change your Seeder password',
    html,
    text,
  };
}

module.exports = {
  buildOtpEmailTemplate,
  buildPasswordResetEmailTemplate,
};
