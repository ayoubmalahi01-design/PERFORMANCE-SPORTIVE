import React, { useState } from 'react'
import { Activity, Languages, LogIn, MailCheck, ShieldCheck } from 'lucide-react'
import { useApp } from '../context/AppContext.jsx'
import { DEMO_PASSWORD, institutionName } from '../lib/db.js'
import { isProductionConfigurationError } from '../lib/supabaseClient.js'
import { LANGUAGES } from '../lib/i18n.js'
import { Button, Card, Field, Input } from '../components/ui.jsx'

function invitationTokenFromUrl() {
  try {
    return new URLSearchParams(window.location.search).get('invite') || ''
  } catch {
    return ''
  }
}

export default function LoginPage() {
  const { db, login, acceptInvitation, t, lang, setLang, supabaseClient } = useApp()
  const isRemote = Boolean(supabaseClient)
  const productionConfigError = isProductionConfigurationError()
  const [email, setEmail] = useState(isRemote || productionConfigError ? '' : 'director@demo.tn')
  const [password, setPassword] = useState(isRemote || productionConfigError ? '' : DEMO_PASSWORD)
  const [token, setToken] = useState(invitationTokenFromUrl)
  const [inviteEmail, setInviteEmail] = useState('')
  const [invitePassword, setInvitePassword] = useState('')
  const [error, setError] = useState('')
  const [inviteResult, setInviteResult] = useState('')
  const [busy, setBusy] = useState(false)

  const submit = async event => {
    event.preventDefault()
    setError('')
    setBusy(true)
    const result = await login(email, password)
    setBusy(false)
    if (!result.ok) {
      const code = String(result.error || '')
      // Only real credential failures say "invalid"; anything else shows its real cause.
      const credentialCodes = ['', 'invalid_credentials', 'invalid_grant', 'auth_failed']
      setError(credentialCodes.includes(code) && !/permission|schema|relation|does not exist/i.test(result.message || '')
        ? t('auth.invalid')
        : `${t('errors.generic')} (${code}${result.message && result.message !== code ? ': ' + result.message : ''})`)
    }
  }

  const submitInvitation = async event => {
    event.preventDefault()
    setError('')
    setInviteResult('')
    setBusy(true)
    const result = isRemote
      ? await acceptInvitation(token.trim(), invitePassword, inviteEmail.trim())
      : await acceptInvitation(token.trim(), invitePassword || DEMO_PASSWORD)
    setBusy(false)
    if (!result.ok) {
      setError(
        result.error === 'email_confirmation_required' ? t('auth.emailConfirmationRequired')
          : result.error === 'expired' ? t('auth.invitationExpired')
            : t('auth.invitationInvalid')
      )
      return
    }
    setInviteResult(t('auth.invitationAccepted'))
  }

  const useAccount = account => {
    setEmail(account.email)
    setPassword(DEMO_PASSWORD)
    setError('')
  }

  const users = (db?.users || []).filter(u => u.role !== 'supervisor' && u.membershipStatus === 'active')

  return (
    <div className="login-shell">
      <div className="login-brand">
        <div className="brand-mark"><Activity size={28} /></div>
        <h1>{t('app.name')}</h1>
        <p>{t('app.tagline')}</p>
        <div className="login-langs">
          <Languages size={16} />
          {LANGUAGES.map(item => (
            <button
              key={item.code}
              className={`lang-pill ${lang === item.code ? 'active' : ''}`}
              onClick={() => setLang(item.code)}
              type="button"
            >
              {item.label}
            </button>
          ))}
        </div>
        {!productionConfigError ? (
          <div className="login-note">
            <ShieldCheck size={16} />
            <span>{t(isRemote ? 'auth.remoteNote' : 'auth.localNote')}</span>
          </div>
        ) : null}
      </div>

      <Card className="login-card" title={t('auth.title')} subtitle={t('auth.subtitle')}>
        {productionConfigError ? (
          <div className="form-error" role="alert">{t('auth.productionConfigMissing')}</div>
        ) : (
          <>
        <form onSubmit={submit} className="form-stack">
          <Field label={t('common.email')} required>
            <Input type="email" value={email} onChange={e => setEmail(e.target.value)} autoComplete="username" required />
          </Field>
          <Field label={t('common.password')} required>
            <Input type="password" value={password} onChange={e => setPassword(e.target.value)} autoComplete="current-password" required />
          </Field>
          {error ? <div className="form-error">{error}</div> : null}
          <Button type="submit" icon={LogIn} disabled={busy}>{t('common.login')}</Button>
        </form>

        <div className="invitation-box">
          <h3><MailCheck size={16} /> {t('auth.invitation')}</h3>
          <p className="muted small">{t(isRemote ? 'auth.invitationHelpRemote' : 'auth.invitationHelp')}</p>
          <form onSubmit={submitInvitation} className="form-stack">
            <Field label={t('auth.invitationToken')} required>
              <Input value={token} onChange={e => setToken(e.target.value)} dir="ltr" required />
            </Field>
            {isRemote ? (
              <Field label={t('auth.invitationEmail')} required>
                <Input
                  type="email"
                  value={inviteEmail}
                  onChange={e => setInviteEmail(e.target.value)}
                  autoComplete="email"
                  required
                />
              </Field>
            ) : null}
            <Field label={t(isRemote ? 'auth.invitationPassword' : 'common.password')}>
              <Input type="password" value={invitePassword} onChange={e => setInvitePassword(e.target.value)} autoComplete="new-password" />
            </Field>
            <Button type="submit" variant="secondary" disabled={busy}>{t('auth.acceptInvitation')}</Button>
          </form>
          {inviteResult ? <div className="form-success">{inviteResult}</div> : null}
        </div>

        {!isRemote && !productionConfigError ? (
          <div className="demo-accounts">
            <h3>{t('auth.demoAccounts')}</h3>
            {users.map(account => (
              <button key={account.id} type="button" className="demo-account" onClick={() => useAccount(account)}>
                <span>
                  <strong>{account.name}</strong>
                  <small>{account.email} · {t(`role.${account.role}`)}</small>
                  <small>{institutionName((db.institutions || []).find(i => i.id === account.institutionId), lang)}</small>
                </span>
                <em>{t('auth.useAccount')}</em>
              </button>
            ))}
            <p className="muted small">{DEMO_PASSWORD}</p>
          </div>
        ) : null}
          </>
        )}
      </Card>
    </div>
  )
}
