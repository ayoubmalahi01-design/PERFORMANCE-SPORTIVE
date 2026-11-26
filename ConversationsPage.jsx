import React, { useEffect, useMemo, useRef, useState } from 'react'
import { Lock, MessageSquarePlus, Send, ShieldCheck, Users } from 'lucide-react'
import { useApp } from '../context/AppContext.jsx'
import {
  conversationsFor, createConversation, markConversationRead, messagesFor,
  sendMessage, unreadCount, usersForInstitution
} from '../lib/db.js'
import {
  Badge, Button, Card, Empty, Field, Input, Modal, PageHeader
} from '../components/ui.jsx'

export default function ConversationsPage() {
  const { db, user, t, mutate, toast, canDo } = useApp()
  const [selectedId, setSelectedId] = useState(null)
  const [open, setOpen] = useState(false)
  const [title, setTitle] = useState('')
  const [participants, setParticipants] = useState([])
  const [draft, setDraft] = useState('')
  const bottomRef = useRef(null)

  const conversations = useMemo(() => conversationsFor(db, user), [db, user])
  const selected = conversations.find(c => c.id === selectedId) || conversations[0] || null
  const messages = selected ? messagesFor(db, user, selected.id) : []
  const colleagues = usersForInstitution(db, user.institutionId).filter(u => u.id !== user.id)

  useEffect(() => {
    if (!canDo('conversations.write')) return
    if (selected && messages.some(m => !(m.readBy || []).includes(user.id))) {
      mutate(draftDB => markConversationRead(draftDB, user, selected.id))
    }
  }, [selected?.id, canDo]) // eslint-disable-line react-hooks/exhaustive-deps

  useEffect(() => {
    if (bottomRef.current) bottomRef.current.scrollTop = bottomRef.current.scrollHeight
  }, [messages.length, selected?.id])

  const send = async event => {
    event.preventDefault()
    if (!selected || !draft.trim()) return
    const result = await mutate((draftDB, actor) => sendMessage(draftDB, actor, selected.id, draft))
    if (result.ok) setDraft('')
    else toast(t('errors.forbidden'), 'error')
  }

  const create = async event => {
    event.preventDefault()
    const result = await mutate((draftDB, actor) => createConversation(draftDB, actor, { title, participantIds: participants }))
    if (result.ok) {
      setOpen(false)
      setTitle('')
      setParticipants([])
      setSelectedId(result.conversation.id)
      toast(t('conversations.created'))
    } else {
      toast(result.error === 'participants' ? t('conversations.needParticipants') : t('errors.requiredFields'), 'error')
    }
  }

  const toggleParticipant = id => {
    setParticipants(current => current.includes(id) ? current.filter(x => x !== id) : [...current, id])
  }

  return (
    <div className="page">
      <PageHeader
        title={t('conversations.title')}
        subtitle={t('conversations.subtitle')}
        actions={canDo('conversations.write') ? <Button icon={MessageSquarePlus} onClick={() => setOpen(true)}>{t('conversations.newConversation')}</Button> : null}
      />

      <p className="muted small"><ShieldCheck size={14} /> {t('conversations.institutionIsolated')}</p>

      <div className="conversation-layout">
        <Card title={t('conversations.title')} padded={false}>
          {conversations.length === 0 ? <Empty text={t('conversations.noConversations')} icon={Users} /> : (
            <ul className="conversation-list">
              {conversations.map(conversation => {
                const unread = unreadCount(db, user, conversation.id)
                return (
                  <li key={conversation.id}>
                    <button
                      className={`conversation-item ${selected?.id === conversation.id ? 'active' : ''}`}
                      onClick={() => setSelectedId(conversation.id)}
                    >
                      <div>
                        <strong>{conversation.title}</strong>
                        <small>{conversation.participantIds.length} {t('conversations.members')}</small>
                      </div>
                      {unread > 0 ? <Badge tone="danger">{unread}</Badge> : null}
                    </button>
                  </li>
                )
              })}
            </ul>
          )}
        </Card>

        <Card
          title={selected ? selected.title : t('conversations.selectConversation')}
          subtitle={selected ? selected.participantIds.map(id => (db.users.find(u => u.id === id) || {}).name).filter(Boolean).join(' · ') : ''}
          padded={false}
        >
          {!selected ? <Empty text={t('conversations.selectConversation')} /> : (
            <div className="chat">
              <div className="chat-body" ref={bottomRef}>
                {messages.length === 0 ? <Empty text={t('conversations.noMessages')} /> : messages.map(message => {
                  const mine = message.senderId === user.id
                  return (
                    <div key={message.id} className={`bubble ${mine ? 'mine' : ''}`}>
                      <div className="bubble-head">
                        <strong>{mine ? t('conversations.you') : message.senderName}</strong>
                        <small>{new Date(message.createdAt).toLocaleString()}</small>
                      </div>
                      <p>{message.body}</p>
                      <span className="bubble-read">
                        {(message.readBy || []).length > 1 ? t('common.read') : t('common.unread')}
                      </span>
                    </div>
                  )
                })}
              </div>
              {canDo('conversations.write') ? (
                <form className="chat-compose" onSubmit={send}>
                  <Input value={draft} onChange={e => setDraft(e.target.value)} placeholder={t('conversations.typeMessage')} />
                  <Button type="submit" icon={Send}>{t('common.send')}</Button>
                </form>
              ) : <p className="muted small chat-compose">{t('tests.viewOnly')}</p>}
            </div>
          )}
        </Card>
      </div>

      <Modal
        open={open}
        title={t('conversations.newConversation')}
        onClose={() => setOpen(false)}
        footer={(
          <>
            <Button variant="ghost" onClick={() => setOpen(false)}>{t('common.cancel')}</Button>
            <Button type="submit" form="conversation-form">{t('conversations.create')}</Button>
          </>
        )}
      >
        <form id="conversation-form" className="form-stack" onSubmit={create}>
          <Field label={t('conversations.titleField')} required>
            <Input value={title} onChange={e => setTitle(e.target.value)} required />
          </Field>
          <Field label={t('conversations.participants')} required>
            <div className="participant-list">
              {colleagues.map(colleague => (
                <label key={colleague.id} className="check-row">
                  <input
                    type="checkbox"
                    checked={participants.includes(colleague.id)}
                    onChange={() => toggleParticipant(colleague.id)}
                  />
                  <span>{colleague.name} — {t(`role.${colleague.role}`)}</span>
                </label>
              ))}
            </div>
          </Field>
          <p className="muted small"><Lock size={14} /> {t('conversations.institutionIsolated')}</p>
        </form>
      </Modal>
    </div>
  )
}
