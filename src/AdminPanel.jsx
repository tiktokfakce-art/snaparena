import React, { useCallback, useEffect, useState } from 'react';
import { supabase } from './lib/supabase';
import { ArrowLeft, Check, ClipboardList, Crown, Flag, LoaderCircle, Plus, RefreshCw, ShieldAlert, Trash2, Users, Vote, X } from 'lucide-react';

const emptyChallenge = { title: '', description: '', category: 'Style vestimentaire', status: 'draft', starts_at: '', ends_at: '' };
const categories = ['Style vestimentaire', 'Photographie', 'Beauté & coiffure', 'Présentation & lifestyle'];

export default function AdminPanel({ session, onToast }) {
  const [checking, setChecking] = useState(true);
  const [allowed, setAllowed] = useState(false);
  const [section, setSection] = useState('overview');
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState('');
  const [stats, setStats] = useState({ challenges: 0, entries: 0, members: 0, votes: 0, duels: 0 });
  const [challenges, setChallenges] = useState([]);
  const [entries, setEntries] = useState([]);
  const [members, setMembers] = useState([]);
  const [duels, setDuels] = useState([]);
  const [challengeForm, setChallengeForm] = useState(emptyChallenge);
  const [editingId, setEditingId] = useState(null);
  const [saving, setSaving] = useState(false);

  const notify = (message) => onToast?.(message);

  const checkAccess = useCallback(async () => {
    setChecking(true); setError('');
    if (!supabase || !session?.user) { setAllowed(false); setChecking(false); return; }
    const { data, error: rpcError } = await supabase.rpc('is_snaparena_admin');
    if (rpcError) { setError('La sécurité administrateur n’est pas encore installée dans Supabase. Exécute le fichier supabase/admin-setup.sql.'); setAllowed(false); }
    else setAllowed(data === true);
    setChecking(false);
  }, [session]);

  const loadAll = useCallback(async () => {
    if (!allowed) return;
    setLoading(true); setError('');
    const [c, e, p, v, d] = await Promise.all([
      supabase.from('challenges').select('*').order('created_at', { ascending: false }),
      supabase.from('entries').select('id,title,category,image_url,status,created_at,user_id,challenge_id').order('created_at', { ascending: false }),
      supabase.from('profiles').select('id,display_name,country,created_at').order('created_at', { ascending: false }),
      supabase.from('votes').select('id', { count: 'exact', head: true }),
      supabase.from('duels').select('id,title,category,status,created_at').order('created_at', { ascending: false })
    ]);
    const firstError = [c,e,p,v,d].find(x => x.error)?.error;
    if (firstError) setError(firstError.message);
    setChallenges(c.data || []); setEntries(e.data || []); setMembers(p.data || []); setDuels(d.data || []);
    setStats({ challenges: c.data?.length || 0, entries: e.data?.length || 0, members: p.data?.length || 0, votes: v.count || 0, duels: d.data?.length || 0 });
    setLoading(false);
  }, [allowed]);

  useEffect(() => { checkAccess(); }, [checkAccess]);
  useEffect(() => { if (allowed) loadAll(); }, [allowed, loadAll]);

  function editChallenge(challenge) {
    setEditingId(challenge.id);
    setChallengeForm({ title: challenge.title || '', description: challenge.description || '', category: challenge.category || categories[0], status: challenge.status || 'draft', starts_at: challenge.starts_at ? challenge.starts_at.slice(0,16) : '', ends_at: challenge.ends_at ? challenge.ends_at.slice(0,16) : '' });
    setSection('challenges');
    window.scrollTo({ top: 0, behavior: 'smooth' });
  }

  async function saveChallenge(event) {
    event.preventDefault(); setSaving(true);
    const payload = { ...challengeForm, starts_at: challengeForm.starts_at ? new Date(challengeForm.starts_at).toISOString() : null, ends_at: challengeForm.ends_at ? new Date(challengeForm.ends_at).toISOString() : null };
    const result = editingId ? await supabase.from('challenges').update(payload).eq('id', editingId) : await supabase.from('challenges').insert(payload);
    setSaving(false);
    if (result.error) { notify(`Erreur : ${result.error.message}`); return; }
    notify(editingId ? 'Challenge modifié.' : 'Challenge créé.'); setChallengeForm(emptyChallenge); setEditingId(null); await loadAll();
  }

  async function deleteChallenge(id) {
    if (!window.confirm('Supprimer définitivement ce challenge ?')) return;
    const { error: deleteError } = await supabase.from('challenges').delete().eq('id', id);
    if (deleteError) notify(`Erreur : ${deleteError.message}`); else { notify('Challenge supprimé.'); await loadAll(); }
  }

  async function moderateEntry(id, status) {
    const { error: updateError } = await supabase.from('entries').update({ status }).eq('id', id);
    if (updateError) notify(`Erreur : ${updateError.message}`); else { notify(status === 'approved' ? 'Participation validée.' : 'Participation refusée.'); await loadAll(); }
  }

  async function updateDuel(id, status) {
    const { error: updateError } = await supabase.from('duels').update({ status }).eq('id', id);
    if (updateError) notify(`Erreur : ${updateError.message}`); else { notify('Statut du duel mis à jour.'); await loadAll(); }
  }

  if (checking) return <section className="section page-section admin-shell"><div className="admin-loading"><LoaderCircle className="spin"/> Vérification des droits administrateur…</div></section>;
  if (!session?.user) return <section className="section page-section admin-shell"><div className="admin-lock"><ShieldAlert/><h1>ACCÈS ADMINISTRATEUR</h1><p>Connecte-toi avec le compte fondateur autorisé pour ouvrir le centre de contrôle SNAPARENA.</p></div></section>;
  if (!allowed) return <section className="section page-section admin-shell"><div className="admin-lock"><ShieldAlert/><h1>ACCÈS REFUSÉ</h1><p>{error || 'Ce compte ne possède pas les droits administrateur.'}</p><button className="outline" onClick={checkAccess}><RefreshCw size={15}/> Vérifier à nouveau</button></div></section>;

  const tabs = [{ id: 'overview', label: 'Vue générale', icon: Crown }, { id: 'challenges', label: 'Challenges', icon: Flag }, { id: 'entries', label: 'Participations', icon: ClipboardList }, { id: 'duels', label: 'Duels', icon: Vote }, { id: 'members', label: 'Membres', icon: Users }];
  return <section className="section page-section admin-shell">
    <div className="admin-heading"><div><div className="eyebrow"><span className="pulse"/> ESPACE FONDATEUR</div><h1 className="page-title">SNAPARENA <span className="lime">ADMIN.</span></h1><p className="muted">Centre de contrôle privé · {session.user.email}</p></div><button className="outline admin-refresh" onClick={loadAll} disabled={loading}><RefreshCw size={15}/> Actualiser</button></div>
    <div className="admin-tabs">{tabs.map(t => <button key={t.id} className={section === t.id ? 'selected' : ''} onClick={() => setSection(t.id)}><t.icon size={15}/>{t.label}</button>)}</div>
    {error && <div className="admin-error"><ShieldAlert size={16}/>{error}</div>}
    {loading && <p className="admin-loading"><LoaderCircle className="spin"/> Actualisation des données…</p>}
    {section === 'overview' && <><div className="admin-stats">{Object.entries({Challenges:stats.challenges,Participations:stats.entries,Membres:stats.members,Votes:stats.votes,Duels:stats.duels}).map(([label,value])=><article className="admin-stat" key={label}><span>{label}</span><strong>{value}</strong></article>)}</div><div className="admin-welcome"><Crown/><div><h2>Bienvenue dans ton centre de contrôle.</h2><p>Crée les challenges officiels, examine les participations et supervise les duels depuis cet espace. Les actions sont enregistrées dans Supabase.</p></div></div><div className="admin-shortcuts"><button className="join-btn" onClick={() => { setSection('challenges'); setEditingId(null); setChallengeForm(emptyChallenge); }}><Plus size={16}/> Créer un challenge</button><button className="outline" onClick={() => setSection('entries')}>Examiner les participations <ArrowLeft size={15}/></button></div></>}
    {section === 'challenges' && <div className="admin-content-grid"><div className="admin-form-card"><h2>{editingId ? 'MODIFIER LE CHALLENGE' : 'NOUVEAU CHALLENGE'}</h2><form className="form" onSubmit={saveChallenge}><label>Titre<input required value={challengeForm.title} onChange={e=>setChallengeForm({...challengeForm,title:e.target.value})} placeholder="Ex. Street Style Challenge"/></label><label>Description<textarea value={challengeForm.description} onChange={e=>setChallengeForm({...challengeForm,description:e.target.value})} placeholder="Présente le thème et les règles…" rows="4"/></label><label>Catégorie<select value={challengeForm.category} onChange={e=>setChallengeForm({...challengeForm,category:e.target.value})}>{categories.map(c=><option key={c}>{c}</option>)}</select></label><label>Statut<select value={challengeForm.status} onChange={e=>setChallengeForm({...challengeForm,status:e.target.value})}><option value="draft">Brouillon</option><option value="open">Publié · inscriptions ouvertes</option><option value="closed">Inscriptions fermées</option><option value="finished">Terminé</option></select></label><label>Date de début<input type="datetime-local" value={challengeForm.starts_at} onChange={e=>setChallengeForm({...challengeForm,starts_at:e.target.value})}/></label><label>Date de fin<input type="datetime-local" value={challengeForm.ends_at} onChange={e=>setChallengeForm({...challengeForm,ends_at:e.target.value})}/></label><button className="join-btn full" disabled={saving}>{saving ? 'Enregistrement…' : editingId ? 'Enregistrer les modifications' : 'Créer le challenge'} <Plus size={16}/></button>{editingId && <button type="button" className="outline full" onClick={()=>{setEditingId(null);setChallengeForm(emptyChallenge)}}>Annuler la modification</button>}</form></div><div className="admin-list-card"><h2>CHALLENGES ({challenges.length})</h2>{challenges.length===0?<p className="muted">Aucun challenge créé.</p>:challenges.map(c=><article className="admin-list-row" key={c.id}><div><b>{c.title}</b><small>{c.category} · {c.status}</small></div><div className="admin-row-actions"><button className="outline" onClick={()=>editChallenge(c)}>Modifier</button><button className="icon-danger" onClick={()=>deleteChallenge(c.id)} aria-label="Supprimer"><Trash2 size={16}/></button></div></article>)}</div></div>}
    {section === 'entries' && <div className="admin-list-card"><h2>PARTICIPATIONS ({entries.length})</h2>{entries.length===0?<p className="muted">Aucune participation pour le moment.</p>:entries.map(e=><article className="admin-entry" key={e.id}><img src={e.image_url} alt={e.title}/><div className="admin-entry-info"><b>{e.title}</b><small>{e.category} · {e.status}</small><small>{new Date(e.created_at).toLocaleDateString('fr-FR')}</small></div><div className="admin-row-actions">{e.status!=='approved'&&<button className="admin-approve" onClick={()=>moderateEntry(e.id,'approved')}><Check size={15}/> Valider</button>}{e.status!=='rejected'&&<button className="icon-danger" onClick={()=>moderateEntry(e.id,'rejected')} aria-label="Refuser"><X size={17}/></button>}</div></article>)}</div>}
    {section === 'duels' && <div className="admin-list-card"><h2>DUELS ({duels.length})</h2>{duels.length===0?<p className="muted">Aucun duel enregistré.</p>:duels.map(d=><article className="admin-list-row" key={d.id}><div><b>{d.title}</b><small>{d.category} · {d.status}</small></div><select aria-label={`Statut de ${d.title}`} value={d.status} onChange={e=>updateDuel(d.id,e.target.value)}><option value="draft">Brouillon</option><option value="open">Ouvert</option><option value="closed">Fermé</option><option value="finished">Terminé</option></select></article>)}</div>}
    {section === 'members' && <div className="admin-list-card"><h2>MEMBRES ({members.length})</h2>{members.length===0?<p className="muted">Aucun membre enregistré.</p>:members.map(m=><article className="admin-list-row" key={m.id}><div><b>{m.display_name || 'Membre SNAPARENA'}</b><small>{m.country || 'Pays non renseigné'} · Inscrit le {new Date(m.created_at).toLocaleDateString('fr-FR')}</small></div><span className="admin-member-tag">MEMBRE</span></article>)}</div>}
  </section>;
}
