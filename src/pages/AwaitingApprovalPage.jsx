import React from 'react'
import { Clock3, ShieldX } from 'lucide-react'
import { useApp } from '../context/AppContext.jsx'
import { Button } from '../components/ui.jsx'

export default function AwaitingApprovalPage() {
  const { t, user, logout, isRejectedMember } = useApp()
  return (
    <div className="auth-shell">
      <div className="auth-card waiting-card">
        <span className="brand-mark"><span>{isRejectedMember ? <ShieldX size={24} /> : <Clock3 size={24} />}</span></span>
        <h1>{t(isRejectedMember ? 'pending.rejectedTitle' : 'pending.title')}</h1>
        <p>{t(isRejectedMember ? 'pending.rejectedBody' : 'pending.body')}</p>
        <div className="muted" dir="auto">{user?.email}</div>
        <Button type="button" variant="ghost" onClick={logout}>{t('common.logout')}</Button>
      </div>
    </div>
  )
}
