# Vercel Environment Variables & Deployment Guide (WrindhaOS)

This document contains the exact environment variables and step-by-step instructions required to deploy the WrindhaOS backend to **Vercel Serverless Production**.

---

## 1. Environment Variables Table

| Variable Name | Description | Value |
| :--- | :--- | :--- |
| `NODE_ENV` | Environment mode | `production` |
| `SUPABASE_URL` | Supabase PostgreSQL API Endpoint | `https://hkeyywopbkmlclsealbz.supabase.co` |
| `SUPABASE_KEY` | Supabase Service Role Key | `<SET_IN_VERCEL_SUPABASE_SERVICE_ROLE_KEY>` |
| `SUPABASE_ANON_KEY` | Supabase Anonymous Client Key | `<SET_IN_VERCEL_SUPABASE_ANON_KEY>` |
| `SUPABASE_SERVICE_ROLE_KEY` | Supabase Master Key | `<SET_IN_VERCEL_SUPABASE_SERVICE_ROLE_KEY>` |
| `DATABASE_URL` | Supabase Postgres Direct Connection | `postgresql://postgres:<YOUR_DB_PASSWORD>@db.<YOUR_PROJECT_REF>.supabase.co:5432/postgres` |
| `JWT_SECRET` | Production JWT Signature Secret | `<GENERATE_32_BYTE_RANDOM_SECRET>` |
| `JWT_EXPIRES_IN` | Session Token Validity Duration | `30d` |
| `EMAIL_PROVIDER` | Email Dispatch Provider | `msg91` |
| `EMAIL_FROM_ADDRESS` | Sender Email Address | `noreply@wrindhaos.in` |
| `EMAIL_FROM_NAME` | Sender Display Name | `WrindhaOS` |
| `EMAIL_DOMAIN` | Email Domain Name | `wrindhaos.in` |
| `EMAIL_SENDER` | Sender Email Identifier | `noreply@wrindhaos.in` |
| `MSG91_AUTH_KEY` | MSG91 Live Authentication Key | `<SET_IN_VERCEL_MSG91_AUTH_KEY>` |
| `MSG91_WIDGET_ID` | MSG91 OTP Widget Identifier | `36687761466f383937303733` |
| `MSG91_OTP_TEMPLATE_ID` | MSG91 Template Identifier | `global_otp` |
| `GOOGLE_PLAY_PACKAGE_NAME` | App package name registered in Play Console | `com.wrindhaos.app` |
| `GOOGLE_PLAY_SERVICE_ACCOUNT_EMAIL` | Service account email for Android Publisher API | `<svc>@<project>.iam.gserviceaccount.com` |
| `GOOGLE_PLAY_PRIVATE_KEY` | Service account private key (keep `\n` escapes) | `<SET_IN_VERCEL_GOOGLE_PLAY_PRIVATE_KEY>` |

> **⚠️ REQUIRED for payments:** Without `GOOGLE_PLAY_SERVICE_ACCOUNT_EMAIL` and
> `GOOGLE_PLAY_PRIVATE_KEY`, the backend CANNOT verify purchases and will return
> HTTP 503 `PLAY_VERIFICATION_NOT_CONFIGURED` for all upgrade attempts. Pro can
> never be activated without a verified purchase.

---

## 2. Raw `.env` Copy/Paste Block for Vercel Bulk Import

Use this block to copy and paste all variables into Vercel's Environment Variables input:

```env
NODE_ENV=production
SUPABASE_URL=https://hkeyywopbkmlclsealbz.supabase.co
SUPABASE_KEY=<SET_IN_VERCEL_SUPABASE_SERVICE_ROLE_KEY>
SUPABASE_ANON_KEY=<SET_IN_VERCEL_SUPABASE_ANON_KEY>
SUPABASE_SERVICE_ROLE_KEY=<SET_IN_VERCEL_SUPABASE_SERVICE_ROLE_KEY>
DATABASE_URL=postgresql://postgres:<YOUR_DB_PASSWORD>@db.<YOUR_PROJECT_REF>.supabase.co:5432/postgres
JWT_SECRET=<GENERATE_32_BYTE_RANDOM_SECRET>
JWT_EXPIRES_IN=30d
EMAIL_PROVIDER=msg91
EMAIL_FROM_ADDRESS=noreply@wrindhaos.in
EMAIL_FROM_NAME=WrindhaOS
EMAIL_DOMAIN=wrindhaos.in
EMAIL_SENDER=noreply@wrindhaos.in
MSG91_AUTH_KEY=<SET_IN_VERCEL_MSG91_AUTH_KEY>
MSG91_WIDGET_ID=36687761466f383937303733
MSG91_OTP_TEMPLATE_ID=global_otp
GOOGLE_PLAY_PACKAGE_NAME=com.wrindhaos.app
GOOGLE_PLAY_SERVICE_ACCOUNT_EMAIL=your-service-account@your-project.iam.gserviceaccount.com
GOOGLE_PLAY_PRIVATE_KEY=<SET_IN_VERCEL_GOOGLE_PLAY_PRIVATE_KEY>
```

---

## 3. Step-by-Step Instructions for Vercel Deployment

1. **Log into Vercel**:
   Go to [Vercel Dashboard](https://vercel.com/dashboard).

2. **Select your WrindhaOS Backend Project**:
   Click on your backend project repository.

3. **Navigate to Environment Variables**:
   Go to **Settings** -> **Environment Variables**.

4. **Add the Variables**:
   - Check **Production**, **Preview**, and **Development**.
   - Paste the block above into the key-value field.
   - Click **Save**.

5. **Redeploy Project**:
   - Go to the **Deployments** tab.
   - Click **...** next to the latest deployment and select **Redeploy** (or push a commit to GitHub `main`).
