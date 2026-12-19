import React, { useCallback, useEffect, useRef, useState } from 'react';
import { Bell, CheckCheck, RefreshCw } from 'lucide-react';

export default function Notifications({
  supabase,
  session,
  toast = () => {},
  onUnreadCount = () => {}
}) {
  const [items, setItems] = useState([]);
  const [loading, setLoading] = useState(true);
  const [busy, setBusy] = useState(false);

  const toastRef = useRef(toast);
  const unreadCallbackRef = useRef(onUnreadCount);

  toastRef.current = toast;
  unreadCallbackRef.current = onUnreadCount;

  const userId = session?.user?.id;

  const loadNotifications = useCallback(async () => {
    if (!supabase || !userId) {
      setItems([]);
      unreadCallbackRef.current(0);
      setLoading(false);
      return;
    }

    setLoading(true);

    const { data, error } = await supabase
      .from('snaparena_notifications')
      .select('id,notification_type,title,message,battle_id,round_number,match_id,read_at,created_at')
      .eq('user_id', userId)
      .order('created_at', { ascending: false })
      .limit(100);

    if (error) {
      toastRef.current('Notifications : ' + error.message);
      setItems([]);
      unreadCallbackRef.current(0);
    } else {
      const rows = data || [];
      setItems(rows);
      unreadCallbackRef.current(
        rows.filter(item => !item.read_at).length
      );
    }

    setLoading(false);
  }, [supabase, userId]);

  useEffect(() => {
    loadNotifications();
  }, [loadNotifications]);

  async function markAsRead(id) {
    if (!supabase || !userId || busy) return;

    setBusy(true);

    const { error } = await supabase
      .from('snaparena_notifications')
      .update({ read_at: new Date().toISOString() })
      .eq('id', id)
      .eq('user_id', userId)
      .is('read_at', null);

    if (error) {
      toastRef.current(
        'Impossible de marquer cette notification comme lue : ' +
        error.message
      );
    } else {
      await loadNotifications();
    }

    setBusy(false);
  }

  async function markAllAsRead() {
    if (!supabase || !userId || busy) return;

    const unread = items.filter(item => !item.read_at);
    if (!unread.length) return;

    setBusy(true);

    const { error } = await supabase
      .from('snaparena_notifications')
      .update({ read_at: new Date().toISOString() })
      .eq('user_id', userId)
      .is('read_at', null);

    if (error) {
      toastRef.current(
        'Impossible de tout marquer comme lu : ' + error.message
      );
    } else {
      await loadNotifications();
      toastRef.current(
        'Toutes les notifications sont marquées comme lues.'
      );
    }

    setBusy(false);
  }

  const unreadCount = items.filter(item => !item.read_at).length;

  if (!session) {
    return (
      <section className="section page-section">
        <div className="eyebrow">TON ESPACE PERSONNEL</div>
        <h1 className="page-title">
          MES <span className="lime">NOTIFICATIONS.</span>
        </h1>
        <div className="empty-state">
          Connecte-toi pour consulter tes notifications.
        </div>
      </section>
    );
  }

  return (
    <section className="section page-section notifications-page">
      <div className="eyebrow">RESTE AU COURANT</div>

      <div className="notifications-heading">
        <div>
          <h1 className="page-title">
            MES <span className="lime">NOTIFICATIONS.</span>
          </h1>

          <p className="muted">
            {unreadCount} notification
            {unreadCount > 1 ? 's' : ''} non lue
            {unreadCount > 1 ? 's' : ''}
          </p>
        </div>

        <div className="notifications-actions">
          <button
            className="outline small"
            onClick={loadNotifications}
            disabled={loading || busy}
          >
            <RefreshCw size={15} /> Actualiser
          </button>

          <button
            className="outline small"
            onClick={markAllAsRead}
            disabled={!unreadCount || busy}
          >
            <CheckCheck size={15} /> Tout lire
          </button>
        </div>
      </div>

      {loading ? (
        <div className="empty-state">
          Chargement des notifications…
        </div>
      ) : items.length === 0 ? (
        <div className="empty-state">
          <Bell size={30} />
          <h3>Aucune notification pour le moment.</h3>
          <p className="muted">
            Les nouvelles informations de tes compétitions apparaîtront ici.
          </p>
        </div>
      ) : (
        <div className="notifications-list">
          {items.map(item => (
            <article
              className={`notification-card ${
                item.read_at ? 'is-read' : 'is-unread'
              }`}
              key={item.id}
            >
              <div className="notification-icon">
                <Bell size={19} />
              </div>

              <div className="notification-content">
                <div className="notification-title-row">
                  <h3>{item.title}</h3>
                  {!item.read_at && (
                    <span className="notification-dot" />
                  )}
                </div>

                <p>{item.message}</p>

                <small>
                  {new Date(item.created_at).toLocaleString('fr-FR', {
                    timeZone: 'Africa/Lubumbashi',
                    dateStyle: 'medium',
                    timeStyle: 'short'
                  })}
                </small>

                {!item.read_at && (
                  <button
                    className="text-link notification-read-button"
                    onClick={() => markAsRead(item.id)}
                    disabled={busy}
                  >
                    Marquer comme lu
                  </button>
                )}
              </div>
            </article>
          ))}
        </div>
      )}
    </section>
  );
}
