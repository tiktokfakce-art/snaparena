import React, { useCallback, useEffect, useState } from 'react';
import { ArrowRight, Crown, Swords, Trophy } from 'lucide-react';

const roundLabel = (n, fallback) => fallback || `Tour ${n}`;
const championName = battle => {
  const finalMatch = battle.matches.find(m => m.winner_entry_id === battle.champion_entry_id);
  if (!finalMatch) return 'Vainqueur du tournoi';
  const winner = finalMatch.winner_entry_id === finalMatch.left_entry_id ? finalMatch.left_entry : finalMatch.right_entry;
  return winner?.profiles?.display_name || winner?.title || 'Vainqueur du tournoi';
};

export default function BattleArena({ supabase, isAdmin=false, session=null, entries=[], toast=()=>{}, onNeedLogin=()=>{} }) {
  const [battles,setBattles]=useState([]);
  const [loading,setLoading]=useState(true);
  const [error,setError]=useState('');
  const [title,setTitle]=useState('');
  const [category,setCategory]=useState('Photographie');
  const [selected,setSelected]=useState([]);
  const [busy,setBusy]=useState(false);
  const [guestRequest,setGuestRequest]=useState(null);
  const [guestEmail,setGuestEmail]=useState('');

  const load=useCallback(async()=>{
    if(!supabase){setLoading(false);setError('Supabase n’est pas configuré.');return;}
    setLoading(true);setError('');
    const {data:bs,error:be}=await supabase.from('snaparena_battles').select('id,title,category,status,champion_entry_id,created_at').order('created_at',{ascending:false});
    if(be){setError(be.message);setBattles([]);setLoading(false);return;}
    const ids=(bs||[]).map(x=>x.id);
    if(!ids.length){setBattles([]);setLoading(false);return;}
    const [mr,vr]=await Promise.all([
      supabase.from('snaparena_battle_matches').select('id,battle_id,round_number,round_name,match_number,left_entry_id,right_entry_id,winner_entry_id,status,left_entry:entries!snaparena_battle_matches_left_entry_id_fkey(id,title,image_url,profiles(display_name)),right_entry:entries!snaparena_battle_matches_right_entry_id_fkey(id,title,image_url,profiles(display_name))').in('battle_id',ids).order('round_number').order('match_number'),
      supabase.from('snaparena_battle_vote_counts').select('match_id,left_votes,right_votes')
    ]);
    if(mr.error){setError(mr.error.message);setBattles([]);setLoading(false);return;}
    const counts=Object.fromEntries((vr.data||[]).map(v=>[v.match_id,{left:Number(v.left_votes||0),right:Number(v.right_votes||0)}]));
    setBattles((bs||[]).map(b=>({...b,matches:(mr.data||[]).filter(m=>m.battle_id===b.id).map(m=>({...m,leftVotes:counts[m.id]?.left||0,rightVotes:counts[m.id]?.right||0}))})));
    setLoading(false);
  },[supabase]);

  useEffect(()=>{load();},[load]);

  useEffect(()=>{
    if(!session?.user)return;
    const raw=localStorage.getItem('snaparena_pending_battle_vote');
    if(!raw)return;
    try{
      const pending=JSON.parse(raw);
      if(pending.email?.toLowerCase()!==session.user.email?.toLowerCase())return;
      localStorage.removeItem('snaparena_pending_battle_vote');
      supabase.from('snaparena_battle_votes').insert({match_id:pending.matchId,voter_email:session.user.email.toLowerCase(),choice:pending.side}).then(async({error})=>{
        toast(error?(error.code==='23505'?'Tu as déjà voté pour cette confrontation.':error.message):'Ton vote vérifié pour le battle est enregistré !');
        if(!error)await load();
      });
    }catch{localStorage.removeItem('snaparena_pending_battle_vote');}
  },[session,supabase,load,toast]);

  async function createBattle(e){
    e.preventDefault();
    if(!isAdmin){toast('Action réservée à l’administration.');return;}
    if(selected.length<2){toast('Sélectionne au moins deux photos validées.');return;}
    setBusy(true);
    const {data,error}=await supabase.rpc('create_snaparena_battle',{p_title:title.trim(),p_category:category,p_entry_ids:selected});
    setBusy(false);
    if(error){toast(error.message);return;}
    toast('Battle créé ! Le tableau des qualifications est prêt.');
    setTitle('');setSelected([]);await load();
  }

  async function publishWinner(match,entryId){
    if(!isAdmin)return;
    if(!window.confirm('Confirmer ce gagnant et le qualifier au tour suivant ?'))return;
    setBusy(true);
    const {data,error}=await supabase.rpc('set_snaparena_battle_match_result',{p_match_id:match.id,p_winner_entry_id:entryId});
    setBusy(false);
    if(error){toast(error.message);return;}
    toast(data||'Résultat publié.');await load();
  }

  async function vote(match,side){
    if(!session?.user){setGuestRequest({matchId:match.id,side});return;}
    setBusy(true);
    const {error}=await supabase.from('snaparena_battle_votes').insert({match_id:match.id,voter_email:session.user.email.toLowerCase(),choice:side});
    setBusy(false);
    if(error){toast(error.code==='23505'?'Tu as déjà voté pour cette confrontation.':error.message);return;}
    toast('Ton vote pour le battle est enregistré !');await load();
  }


  async function sendGuestVoteLink(e){
    e.preventDefault();
    if(!guestRequest||!guestEmail.includes('@')){toast('Entre une adresse e-mail valide.');return;}
    setBusy(true);
    const {error}=await supabase.auth.signInWithOtp({email:guestEmail.trim(),options:{shouldCreateUser:true,emailRedirectTo:window.location.origin}});
    setBusy(false);
    if(error){toast(error.message);return;}
    localStorage.setItem('snaparena_pending_battle_vote',JSON.stringify({...guestRequest,email:guestEmail.trim().toLowerCase()}));
    setGuestRequest(null);setGuestEmail('');toast('Lien envoyé ! Ouvre ton e-mail pour confirmer ton vote.');
  }

  const approved=entries.filter(e=>e.status==='approved');
  return <div className="battle-arena">
    {isAdmin&&<section className="admin-block">
      <h2><Swords size={18}/> CRÉER UN BATTLE À ÉLIMINATION</h2>
      <p className="muted">Choisis autant de photos validées que nécessaire. Le système prépare automatiquement les tours et les exemptions si le nombre n’est pas une puissance de deux.</p>
      <form className="form admin-form" onSubmit={createBattle}>
        <label>Nom du battle<input required value={title} onChange={e=>setTitle(e.target.value)} placeholder="Ex. SNAPARENA WORLD PHOTO CUP"/></label>
        <label>Catégorie<select value={category} onChange={e=>setCategory(e.target.value)}><option>Photographie</option><option>Style vestimentaire</option><option>Beauté & coiffure</option><option>Présentation & lifestyle</option></select></label>
        <div className="battle-entry-picker"><b>Photos participantes ({selected.length} sélectionnée(s))</b>
          {approved.length===0?<p className="tiny-note">Aucune photo validée pour le moment.</p>:approved.map(entry=><label className="battle-entry-option" key={entry.id}><input type="checkbox" checked={selected.includes(entry.id)} onChange={e=>setSelected(v=>e.target.checked?[...v,entry.id]:v.filter(id=>id!==entry.id))}/><img src={entry.image_url} alt=""/><span><b>{entry.title}</b><small>{entry.profiles?.display_name||'Membre SNAPARENA'}</small></span></label>)}
        </div>
        <button className="join-btn full" disabled={busy||selected.length<2}>{busy?'Création…':`Créer le battle avec ${selected.length} photo(s)`} <ArrowRight size={16}/></button>
      </form>
    </section>}

    {guestRequest&&<form className="form battle-guest-form" onSubmit={sendGuestVoteLink}><b>Voter avec ton adresse e-mail</b><p className="muted">Entre ton e-mail. Un lien de vérification sera envoyé ; un seul vote est autorisé par adresse et par confrontation.</p><label>Adresse e-mail<input type="email" required value={guestEmail} onChange={e=>setGuestEmail(e.target.value)} placeholder="toi@exemple.com"/></label><div className="admin-controls"><button className="join-btn" disabled={busy}>{busy?'Envoi…':'Recevoir le lien de vote'}</button><button type="button" className="outline" onClick={()=>setGuestRequest(null)}>Annuler</button></div></form>}
    <section className="battle-public">
      <div className="section-head"><div><div className="eyebrow">LA ROUTE VERS LA FINALE</div><h2>BATTLES <span className="lime">À ÉLIMINATION</span></h2></div><button className="text-link" onClick={load}>Actualiser ↻</button></div>
      {loading?<div className="empty-state">Chargement des battles…</div>:error?<div className="empty-state"><b>Impossible de charger les battles.</b><p>{error}</p></div>:battles.length===0?<div className="empty-state">Aucun battle collectif publié pour le moment.</div>:battles.map(b=><article className="battle-card" key={b.id}>
        <div className="battle-card-head"><div><span className="eyebrow">{b.category} · {b.status==='finished'?'TERMINÉ':'EN COURS'}</span><h3>{b.title}</h3></div>{b.status==='finished'?<Crown className="rank-crown"/>:<Swords className="lime-icon"/>}</div>
        {b.status==='finished'&&<p className="battle-champion"><Trophy size={17}/> Champion : {championName(b)}</p>}
        <div className="battle-rounds">{[...new Set(b.matches.map(m=>m.round_number))].sort((a,c)=>a-c).map(round=><section className="battle-round" key={round}><h4>{roundLabel(round,b.matches.find(m=>m.round_number===round)?.round_name)}</h4><div className="battle-match-list">{b.matches.filter(m=>m.round_number===round).map(m=><div className="battle-match" key={m.id}>
          <div className="battle-match-participants">
            {[['left',m.left_entry,m.leftVotes],['right',m.right_entry,m.rightVotes]].map(([side,entry,votes])=><div className={'battle-side '+(m.winner_entry_id===entry?.id?'winner':'')} key={side}>{entry?<><img src={entry.image_url} alt=""/><span><b>{entry.profiles?.display_name||entry.title}</b><small>{votes} vote(s)</small></span>{m.status==='open'&&!isAdmin&&<button className="outline small" disabled={busy} onClick={()=>vote(m,side)}>Voter</button>}{isAdmin&&m.status==='open'&&<button className="outline small" disabled={busy} onClick={()=>publishWinner(m,entry.id)}>Qualifier</button>}</>:<span className="battle-empty-slot">En attente</span>}</div>)}
          </div>
          <div className="battle-match-foot">{m.status==='finished'?'Confrontation terminée':m.status==='open'?'Votes ouverts':'En attente des qualifiés'}</div>
        </div>)}</div></section>)}</div>
      </article>)}
      <p className="tiny-note">Les votes des battles sont ouverts au public après vérification de l’adresse e-mail. Un vote par adresse et par confrontation. Les administrateurs publient les gagnants pour faire avancer le tableau.</p>
    </section>
  </div>;
}
