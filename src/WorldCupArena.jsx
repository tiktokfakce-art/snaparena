import React, { useCallback, useEffect, useState } from 'react';
import { Trophy, Users, Clock3, CalendarDays, RefreshCw, Crown } from 'lucide-react';
import './world-cup.css';
import { uploadPhoto } from './lib/cloudinary';

const formatDate = value => value
  ? new Date(value).toLocaleString('fr-FR', {
      timeZone: 'Africa/Lubumbashi',
      dateStyle: 'medium',
      timeStyle: 'short'
    })
  : 'Date à définir';

const countdown = value => {
  if (!value) return '';
  const ms = Math.max(0, new Date(value).getTime() - Date.now());
  const days = Math.floor(ms / 86400000);
  const hours = Math.floor(ms % 86400000 / 3600000);
  const minutes = Math.floor(ms % 3600000 / 60000);
  const seconds = Math.floor(ms % 60000 / 1000);

  return `${days}j ${String(hours).padStart(2,'0')}h ${String(minutes).padStart(2,'0')}m ${String(seconds).padStart(2,'0')}s`;
};

const countryFlag = value => {
  if (!value) return '🌍';

  const name = value
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .trim();

  const flags = {
    'rdc': '🇨🇩',
    'congo kinshasa': '🇨🇩',
    'republique democratique du congo': '🇨🇩',
    'democratic republic of the congo': '🇨🇩',
    'congo': '🇨🇬',
    'republique du congo': '🇨🇬',
    'congo brazzaville': '🇨🇬',
    'republic of the congo': '🇨🇬',
    'angola': '🇦🇴',
    'france': '🇫🇷',
    'belgique': '🇧🇪',
    'belgium': '🇧🇪',
    'cote d ivoire': '🇨🇮',
    'cote divoire': '🇨🇮',
    'cote-d-ivoire': '🇨🇮',
    'cameroun': '🇨🇲',
    'cameroon': '🇨🇲',
    'senegal': '🇸🇳',
    'mali': '🇲🇱',
    'guinee': '🇬🇳',
    'gabon': '🇬🇦',
    'togo': '🇹🇬',
    'benin': '🇧🇯',
    'burkina faso': '🇧🇫',
    'niger': '🇳🇪',
    'tchad': '🇹🇩',
    'tanzanie': '🇹🇿',
    'kenya': '🇰🇪',
    'ouganda': '🇺🇬',
    'rwanda': '🇷🇼',
    'burundi': '🇧🇮',
    'afrique du sud': '🇿🇦',
    'south africa': '🇿🇦',
    'zambie': '🇿🇲',
    'zambia': '🇿🇲',
    'zimbabwe': '🇿🇼',
    'nigeria': '🇳🇬',
    'ghana': '🇬🇭',
    'maroc': '🇲🇦',
    'algerie': '🇩🇿',
    'tunisie': '🇹🇳',
    'egypte': '🇪🇬',
    'etats-unis': '🇺🇸',
    'united states': '🇺🇸',
    'usa': '🇺🇸',
    'canada': '🇨🇦',
    'bresil': '🇧🇷',
    'brazil': '🇧🇷',
    'argentine': '🇦🇷',
    'argentina': '🇦🇷',
    'espagne': '🇪🇸',
    'spain': '🇪🇸',
    'portugal': '🇵🇹',
    'allemagne': '🇩🇪',
    'germany': '🇩🇪',
    'italie': '🇮🇹',
    'italy': '🇮🇹',
    'royaume-uni': '🇬🇧',
    'united kingdom': '🇬🇧',
    'uk': '🇬🇧',
    'chine': '🇨🇳',
    'china': '🇨🇳',
    'inde': '🇮🇳',
    'india': '🇮🇳',
    'japon': '🇯🇵',
    'japan': '🇯🇵'
  };

  return flags[name] || '🌍';
};

const statusLabels = {
  registration_open: 'Inscriptions ouvertes',
  draw_ready: 'Tirage effectué',
  in_progress: 'Tournoi en cours',
  finished: 'Terminé',
  cancelled: 'Annulé',
  scheduled: 'Programmé',
  preparation: 'Préparation des photos',
  open: 'Votes ouverts',
  awaiting_admin: 'Décision administrative',
  completed: 'Tour terminé',
  waiting: 'En attente'
};

export default function WorldCupArena({
  supabase,
  session,
  toast = () => {},
  isAdmin = false,
  isMember = false,
  profile = null
}) {
  const [cups, setCups] = useState([]);
  const [selectedId, setSelectedId] = useState(null);
  const [rounds, setRounds] = useState([]);
  const [matches, setMatches] = useState([]);
  const [participants, setParticipants] = useState([]);
  const [voteCounts, setVoteCounts] = useState([]);
  const [registrations, setRegistrations] = useState([]);
  const [entries, setEntries] = useState([]);
  const [myRegistration, setMyRegistration] = useState(null);
  const [selectedEntryId, setSelectedEntryId] = useState('');
  const [busy, setBusy] = useState(false);
  const [tick, setTick] = useState(0);
  const [guestRequest, setGuestRequest] = useState(null);
  const [guestEmail, setGuestEmail] = useState('');
  const [roundPhotoFile, setRoundPhotoFile] = useState(null);
  const [roundPhotoTitle, setRoundPhotoTitle] = useState('');
  const [photoRound, setPhotoRound] = useState(null);
  const [newCup, setNewCup] = useState({
    title: '',
    category: 'Style vestimentaire',
    registrationDeadline: '',
    schedule: [
      { round_name: 'Premier tour', scheduled_at: '', durationHours: 24 },
      { round_name: 'Huitièmes de finale', scheduled_at: '', durationHours: 24 },
      { round_name: 'Quarts de finale', scheduled_at: '', durationHours: 24 },
      { round_name: 'Demi-finales', scheduled_at: '', durationHours: 48 },
      { round_name: 'Finale', scheduled_at: '', durationHours: 120 }
    ]
  });


  const selected = cups.find(c => c.id === selectedId) || cups[0] || null;

  const load = useCallback(async () => {
    if (!supabase) return;

    const { data: cupData, error: cupError } = await supabase
      .from('snaparena_world_cups')
      .select('*')
      .order('created_at', { ascending: false });

    if (cupError) {
      toast(cupError.message);
      return;
    }

    const allCups = cupData || [];
    setCups(allCups);

    const current = allCups.find(c => c.id === selectedId) || allCups[0];

    if (!current) {
      setRounds([]);
      setMatches([]);
      setParticipants([]);
      setVoteCounts([]);
      return;
    }

    if (current.id !== selectedId) setSelectedId(current.id);

    const [roundResult, matchResult, participantResult, countResult] =
      await Promise.all([
        supabase.from('snaparena_world_cup_rounds')
          .select('*')
          .eq('battle_id', current.id)
          .order('round_number'),

        supabase.from('snaparena_world_cup_matches')
          .select('*')
          .eq('battle_id', current.id)
          .order('round_number')
          .order('match_number'),

        supabase.from('snaparena_world_cup_participants')
          .select('*')
          .eq('battle_id', current.id)
          .order('round_number'),

        supabase.from('snaparena_world_cup_vote_counts')
          .select('*')
      ]);

    const failed = [roundResult, matchResult, participantResult, countResult]
      .find(result => result.error);

    if (failed) {
      toast(failed.error.message);
      return;
    }

    setRounds(roundResult.data || []);
    setMatches(matchResult.data || []);
    setParticipants(participantResult.data || []);
    setVoteCounts(countResult.data || []);

    if (session?.user) {
      const [entryResult, registrationResult] = await Promise.all([
        supabase.from('entries')
          .select('id,title,category,image_url,created_at')
          .eq('user_id', session.user.id)
          .eq('status', 'approved')
          .order('created_at', { ascending: false }),
        supabase.from('snaparena_world_cup_registrations')
          .select('id,status,entry_id')
          .eq('battle_id', current.id)
          .eq('user_id', session.user.id)
          .maybeSingle()
      ]);

      if (entryResult.error) toast(entryResult.error.message);
      else setEntries(entryResult.data || []);

      if (registrationResult.error) toast(registrationResult.error.message);
      else {
        setMyRegistration(registrationResult.data || null);
        setSelectedEntryId(registrationResult.data?.entry_id || '');
      }
    } else {
      setEntries([]);
      setMyRegistration(null);
      setSelectedEntryId('');
    }

    if (isAdmin) {
      const { data, error } = await supabase.rpc(
        'list_snaparena_world_cup_registrations',
        { p_battle_id: current.id }
      );

      if (error) toast(error.message);
      else setRegistrations(data || []);
    }
  }, [supabase, selectedId, isAdmin, toast, session?.user?.id]);

  useEffect(() => {
    load();
  }, [load]);

  useEffect(() => {
    const timer = setInterval(() => setTick(value => value + 1), 1000);
    return () => clearInterval(timer);
  }, []);

  useEffect(() => {
    if (!session?.user || !supabase) return;

    const raw = localStorage.getItem('snaparena_pending_world_cup_vote');
    if (!raw) return;

    try {
      const pending = JSON.parse(raw);

      if (!session.user.email_confirmed_at && !session.user.confirmed_at) {
        toast("Confirme ton adresse e-mail avant de voter.");
        return;
      }

      if (pending.email?.toLowerCase() !== session.user.email?.toLowerCase()) return;

      localStorage.removeItem('snaparena_pending_world_cup_vote');

      supabase.from('snaparena_world_cup_votes').insert({
        match_id: pending.matchId,
        voter_email: session.user.email.toLowerCase(),
        choice: pending.side
      }).then(async ({ error }) => {
        toast(error
          ? (error.code === '23505'
              ? 'Tu as déjà voté pour ce match.'
              : error.message)
          : 'Ton vote vérifié pour la World Cup est enregistré !');

        if (!error) await load();
      });
    } catch {
      localStorage.removeItem('snaparena_pending_world_cup_vote');
    }
  }, [session, supabase, load, toast]);

  async function voteWorldCup(match, side) {
    if (match.status !== 'open') {
      toast('Les votes ne sont pas ouverts pour ce match.');
      return;
    }

    if (!session?.user) {
      setGuestRequest({ matchId: match.id, side });
      return;
    }

    if (!session.user.email_confirmed_at && !session.user.confirmed_at) {
      toast("Confirme ton adresse e-mail avant de voter.");
      return;
    }

    setBusy(true);
    const { error } = await supabase
      .from('snaparena_world_cup_votes')
      .insert({
        match_id: match.id,
        voter_email: session.user.email.toLowerCase(),
        choice: side
      });
    setBusy(false);

    if (error) {
      toast(error.code === '23505'
        ? 'Tu as déjà voté pour ce match.'
        : error.message);
      return;
    }

    toast('Ton vote pour la World Cup est enregistré !');
    await load();
  }

  async function resolveWorldCupTie(match, participant) {
    if (!isAdmin || !participant || !match.needs_admin_decision) {
      toast("Cette action est réservée à l’administration.");
      return;
    }

    if (!window.confirm(`Confirmer ${participant.display_name || "ce participant"} comme gagnant de ce match ?`)) {
      return;
    }

    setBusy(true);
    try {
      const { data, error } = await supabase.rpc(
        "resolve_snaparena_world_cup_tie",
        {
          p_match_id: match.id,
          p_winner_participant_id: participant.id
        }
      );

      if (error) throw error;

      toast(data || "Gagnant confirmé. Qualification enregistrée.");
      await load();
    } catch (error) {
      toast(error.message || "Impossible de confirmer le gagnant.");
    } finally {
      setBusy(false);
    }
  }

  async function sendWorldCupVoteLink(e) {
    e.preventDefault();

    if (!guestRequest || !guestEmail.includes('@')) {
      toast('Entre une adresse e-mail valide.');
      return;
    }

    setBusy(true);
    const { error } = await supabase.auth.signInWithOtp({
      email: guestEmail.trim(),
      options: {
        shouldCreateUser: true,
        emailRedirectTo: window.location.origin
      }
    });
    setBusy(false);

    if (error) {
      toast(error.message);
      return;
    }

    localStorage.setItem(
      'snaparena_pending_world_cup_vote',
      JSON.stringify({
        ...guestRequest,
        email: guestEmail.trim().toLowerCase()
      })
    );

    setGuestRequest(null);
    setGuestEmail('');
    toast('Lien envoyé ! Ouvre ton e-mail pour confirmer ton vote.');
  }


  async function createWorldCup(e) {
    e.preventDefault();

    if (!isAdmin || !session?.user) {
      toast("Action réservée à l’administration.");
      return;
    }

    if (!newCup.title.trim() || !newCup.registrationDeadline ||
        newCup.schedule.some(round => !round.scheduled_at)) {
      toast("Complète tous les champs du calendrier.");
      return;
    }

    const schedule = newCup.schedule.map((round, index) => ({
      round_number: index + 1,
      round_name: round.round_name,
      scheduled_at: new Date(round.scheduled_at).toISOString(),
      duration_minutes: Math.round(Number(round.durationHours) * 60)
    }));

    const deadline = new Date(newCup.registrationDeadline).getTime();
    const dates = schedule.map(round => new Date(round.scheduled_at).getTime());

    if (schedule.some(round => !Number.isFinite(round.duration_minutes) ||
        round.duration_minutes < 1)) {
      toast("Vérifie les durées des tours.");
      return;
    }

    if (deadline <= Date.now() || dates[0] < deadline + 3600000) {
      toast("Prévois au moins une heure entre la clôture et le premier tour.");
      return;
    }

    if (dates.some((date, index) =>
        date <= Date.now() || (index > 0 && date <= dates[index - 1]))) {
      toast("Les dates doivent être futures et dans l’ordre.");
      return;
    }

    setBusy(true);
    try {
      const { error } = await supabase.rpc("create_snaparena_world_cup", {
        p_title: newCup.title.trim(),
        p_category: newCup.category,
        p_registration_deadline: new Date(newCup.registrationDeadline).toISOString(),
        p_first_round_at: schedule[0].scheduled_at,
        p_schedule: schedule
      });

      if (error) throw error;

      toast("Tournoi World Cup créé avec succès !");
      setNewCup({
        title: "",
        category: "Style vestimentaire",
        registrationDeadline: "",
        schedule: [
          { round_name: "Premier tour", scheduled_at: "", durationHours: 24 },
          { round_name: "Huitièmes de finale", scheduled_at: "", durationHours: 24 },
          { round_name: "Quarts de finale", scheduled_at: "", durationHours: 24 },
          { round_name: "Demi-finales", scheduled_at: "", durationHours: 48 },
          { round_name: "Finale", scheduled_at: "", durationHours: 120 }
        ]
      });
      await load();
    } catch (error) {
      toast(error.message || "Impossible de créer le tournoi.");
    } finally {
      setBusy(false);
    }
  }

  async function saveRoundPhoto(e) {
    e.preventDefault();

    if (!session?.user || !isMember) {
      toast("Seuls les membres connectés peuvent modifier leur photo.");
      return;
    }

    if (!photoRound || photoRound.status !== 'preparation') {
      toast("La période de préparation est terminée.");
      return;
    }

    if (new Date(photoRound.preparation_ends_at).getTime() <= Date.now()) {
      toast("Le délai de changement de photo est expiré.");
      return;
    }

    if (!roundPhotoFile) {
      toast("Choisis une nouvelle photo.");
      return;
    }

    if (!roundPhotoTitle.trim()) {
      toast("Entre un titre pour ta photo.");
      return;
    }

    setBusy(true);

    try {
      const uploaded = await uploadPhoto(roundPhotoFile);

      const { error } = await supabase.rpc(
        'update_snaparena_world_cup_photo',
        {
          p_battle_id: selected.id,
          p_round_number: photoRound.round_number,
          p_photo_title: roundPhotoTitle.trim(),
          p_image_url: uploaded.url
        }
      );

      if (error) throw error;

      toast("Ta nouvelle photo est enregistrée pour ce tour !");
      setRoundPhotoFile(null);
      setRoundPhotoTitle("");
      setPhotoRound(null);

      await load();
    } catch (error) {
      toast("Changement de photo : " + error.message);
    } finally {
      setBusy(false);
    }
  }

  async function registerForWorldCup() {
    if (!session?.user) {
      toast("Connecte-toi pour t'inscrire à la World Cup.");
      return;
    }

    if (!isMember) {
      toast("Seuls les membres SNAPARENA peuvent participer.");
      return;
    }

    if (!selected || selected.status !== 'registration_open') {
      toast("Les inscriptions ne sont pas ouvertes.");
      return;
    }

    if (new Date(selected.registration_deadline).getTime() <= Date.now()) {
      toast("La période d'inscription est terminée.");
      return;
    }

    if (!selectedEntryId) {
      toast("Choisis une photo validée.");
      return;
    }

    setBusy(true);
    try {
      const { error } = await supabase.rpc(
        'register_snaparena_world_cup',
        {
          p_battle_id: selected.id,
          p_entry_id: selectedEntryId
        }
      );

      if (error) throw error;

      toast("Ton inscription à la World Cup est enregistrée !");
      await load();
    } catch (error) {
      toast(error.message || "Impossible d'enregistrer ton inscription.");
    } finally {
      setBusy(false);
    }
  }

  const participantById = new Map(
    participants.map(participant => [participant.id, participant])
  );

  const countsByMatch = new Map(
    voteCounts.map(count => [count.match_id, count])
  );

  const finalRoundNumber = rounds.length
    ? Math.max(...rounds.map(round => round.round_number))
    : 0;

  const finalMatch = matches.find(match =>
    match.round_number === finalRoundNumber &&
    match.match_number === 1
  );

  const champion = selected?.status === 'finished' && finalMatch?.winner_participant_id
    ? participantById.get(finalMatch.winner_participant_id)
    : null;


  const activeRound =
    rounds.find(round => ['preparation', 'open', 'awaiting_admin'].includes(round.status)) ||
    rounds.find(round => round.status === 'scheduled');

  const myActiveParticipant = activeRound && session?.user
    ? participants.find(participant =>
        participant.round_number === activeRound.round_number &&
        participant.user_id === session.user.id
      )
    : null;

  return (
    <div className="wc-wrap">
      {isAdmin && (
        <section className="wc-admin">
          <h3>CRÉER UNE WORLD CUP</h3>
          <form className="wc-create-form" onSubmit={createWorldCup}>
            <label>
              Nom du tournoi
              <input required value={newCup.title}
                onChange={e => setNewCup(v => ({...v, title: e.target.value}))}
                placeholder="SNAPARENA WORLD CUP 2027" />
            </label>

            <label>
              Catégorie
              <select value={newCup.category}
                onChange={e => setNewCup(v => ({...v, category: e.target.value}))}>
                <option>Style vestimentaire</option>
                <option>Beauté & coiffure</option>
                <option>Présentation & lifestyle</option>
                <option>Photographie & créativité</option>
              </select>
            </label>

            <label>
              Date limite des inscriptions
              <input type="datetime-local" required
                value={newCup.registrationDeadline}
                onChange={e => setNewCup(v => ({...v, registrationDeadline: e.target.value}))} />
            </label>

            <h4>CALENDRIER DES TOURS</h4>
            <p className="muted">Prévois jusqu’à 5 tours. Après le tirage au sort, SNAPARENA adaptera automatiquement le tournoi au nombre de participants et supprimera les tours inutiles. Chaque tour conserve sa date et sa durée programmées.</p>

            {newCup.schedule.map((round, index) => (
              <div className="wc-schedule-row" key={index}>
                <b>{index + 1}. {round.round_name}</b>
                <label>
                  Date prévue
                  <input type="datetime-local" required
                    value={round.scheduled_at}
                    onChange={e => setNewCup(v => ({
                      ...v,
                      schedule: v.schedule.map((item, i) =>
                        i === index ? {...item, scheduled_at: e.target.value} : item)
                    }))} />
                </label>
                <label>
                  Durée des votes (heures)
                  <input type="number" min="1" max="720" required
                    value={round.durationHours}
                    onChange={e => setNewCup(v => ({
                      ...v,
                      schedule: v.schedule.map((item, i) =>
                        i === index ? {...item, durationHours: e.target.value} : item)
                    }))} />
                </label>
              </div>
            ))}

            <button className="join-btn full" disabled={busy}>
              {busy ? 'Création en cours…' : 'Créer le tournoi'}
              <Trophy size={16}/>
            </button>
          </form>
        </section>
      )}

      {guestRequest && (
        <form className="form wc-guest-vote" onSubmit={sendWorldCupVoteLink}>
          <b>VOTER POUR LA WORLD CUP</b>
          <p className="muted">
            Entre ton adresse e-mail. Nous t'enverrons un lien de vérification.
            Une seule voix est autorisée par adresse et par match.
          </p>
          <label>
            Adresse e-mail
            <input
              type="email"
              required
              value={guestEmail}
              onChange={e => setGuestEmail(e.target.value)}
              placeholder="toi@exemple.com"
            />
          </label>
          <div className="admin-controls">
            <button className="join-btn" disabled={busy}>
              {busy ? 'Envoi…' : 'Recevoir le lien de vote'}
            </button>
            <button
              type="button"
              className="outline"
              onClick={() => setGuestRequest(null)}
            >
              Annuler
            </button>
          </div>
        </form>
      )}

      <header className="wc-heading">
        <div>
          <span className="eyebrow">TOURNOIS À ÉLIMINATION</span>
          <h2>SNAPARENA <em>WORLD CUP</em></h2>
          <p className="muted">32 participants maximum. Un seul champion.</p>
        </div>
        <button className="outline" onClick={load} disabled={busy}>
          <RefreshCw size={16}/> Actualiser
        </button>
      </header>

      {!cups.length && (
        <p className="muted">Aucun tournoi World Cup pour le moment.</p>
      )}

      {cups.length > 0 && (
        <div className="wc-cup-list">
          {cups.map(cup => (
            <button
              key={cup.id}
              className={`wc-cup-tab ${selected?.id === cup.id ? 'active' : ''}`}
              onClick={() => setSelectedId(cup.id)}
            >
              {cup.title}
              <small>{statusLabels[cup.status] || cup.status}</small>
            </button>
          ))}
        </div>
      )}

      {selected && (
        <>
          <section className="wc-overview">
            <div>
              <Trophy/>
              <b>{selected.title}</b>
              <span>{selected.category}</span>
            </div>
            <div>
              <CalendarDays/>
              <span>Clôture des inscriptions</span>
              <b>{formatDate(selected.registration_deadline)}</b>
              <small>{countdown(selected.registration_deadline)}</small>
            </div>
            <div>
              <Users/>
              <span>Participants</span>
              <b>Minimum 4 — Maximum 32</b>
            </div>
          </section>

          {selected.status === 'registration_open' && session?.user && isMember && (
            <section className="wc-registration wc-admin">
              <h3>PARTICIPER À LA WORLD CUP</h3>

              {myRegistration ? (
                <div className="wc-registration-status">
                  <b>Ton inscription : {statusLabels[myRegistration.status] || myRegistration.status}</b>
                  <p>Ta demande est enregistrée pour ce tournoi.</p>
                  {myRegistration.status === 'approved' && (
                    <p>Ta participation est prête pour le tirage au sort.</p>
                  )}
                  {myRegistration.status === 'selected' && (
                    <p>Félicitations ! Tu fais partie des participants sélectionnés.</p>
                  )}
                  {myRegistration.status === 'not_selected' && (
                    <p>Tu n'as pas été retenu lors du tirage au sort.</p>
                  )}
                </div>
              ) : (
                <>
                  <p className="muted">Choisis une photo déjà validée par la modération pour participer.</p>

                  {entries.length === 0 ? (
                    <p className="muted">Tu n'as aucune photo validée pour le moment. Publie une photo et attends sa validation.</p>
                  ) : (
                    <>
                      <label className="wc-entry-label">
                        Ta photo de compétition
                        <select
                          value={selectedEntryId}
                          onChange={e => setSelectedEntryId(e.target.value)}
                        >
                          <option value="">Choisir une photo</option>
                          {entries.map(entry => (
                            <option key={entry.id} value={entry.id}>
                              {entry.title} — {entry.category}
                            </option>
                          ))}
                        </select>
                      </label>

                      {entries.find(entry => entry.id === selectedEntryId) && (
                        <img
                          className="wc-entry-preview"
                          src={entries.find(entry => entry.id === selectedEntryId).image_url}
                          alt="Aperçu de ta photo"
                        />
                      )}

                      <button
                        className="join-btn full"
                        onClick={registerForWorldCup}
                        disabled={busy || !selectedEntryId}
                      >
                        {busy ? 'Inscription en cours…' : 'Confirmer mon inscription'}
                      </button>
                    </>
                  )}
                </>
              )}
            </section>
          )}

          {activeRound && (
            <section className="wc-round-state">
              <h3>{activeRound.round_name}</h3>
              <b>{statusLabels[activeRound.status] || activeRound.status}</b>

              {activeRound.status === 'preparation' && (
                <p><Clock3/> Préparation : {countdown(activeRound.preparation_ends_at)}</p>
              )}

              {activeRound.status === 'preparation' &&
                myActiveParticipant && isMember && (
                  <div className="wc-photo-preparation">
                    <h4>TA PHOTO POUR CE TOUR</h4>
                    <p className="muted">
                      Tu es qualifié ! Tu peux garder ta photo actuelle ou la remplacer
                      avant la fin du compte à rebours.
                    </p>

                    <img
                      className="wc-entry-preview"
                      src={myActiveParticipant.image_url}
                      alt="Ta photo actuelle pour ce tour"
                    />

                    {!photoRound ? (
                      <button
                        type="button"
                        className="join-btn"
                        onClick={() => {
                          setPhotoRound(activeRound);
                          setRoundPhotoTitle(myActiveParticipant.photo_title || '');
                        }}
                      >
                        Changer ma photo
                      </button>
                    ) : photoRound.id === activeRound.id ? (
                      <form className="form" onSubmit={saveRoundPhoto}>
                        <label>
                          Titre de la nouvelle photo
                          <input
                            required
                            value={roundPhotoTitle}
                            onChange={e => setRoundPhotoTitle(e.target.value)}
                            placeholder="Titre de ma photo"
                          />
                        </label>

                        <label>
                          Choisir une nouvelle photo
                          <input
                            type="file"
                            accept="image/*"
                            required
                            onChange={e => setRoundPhotoFile(e.target.files?.[0] || null)}
                          />
                        </label>

                        <div className="admin-controls">
                          <button className="join-btn" disabled={busy || !roundPhotoFile}>
                            {busy ? 'Enregistrement…' : 'Enregistrer ma nouvelle photo'}
                          </button>
                          <button
                            type="button"
                            className="outline"
                            disabled={busy}
                            onClick={() => {
                              setPhotoRound(null);
                              setRoundPhotoFile(null);
                              setRoundPhotoTitle('');
                            }}
                          >
                            Garder ma photo actuelle
                          </button>
                        </div>
                      </form>
                    ) : null}
                  </div>
                )}

              {activeRound.status === 'open' && (
                <p><Clock3/> Fin des votes : {countdown(activeRound.ends_at)}</p>
              )}

              {activeRound.status === 'scheduled' && (
                <p><CalendarDays/> Date prévue : {formatDate(activeRound.scheduled_at)}</p>
              )}
            </section>
          )}

          <div className="wc-bracket">
            {rounds.map(round => (
              <section className="wc-round" key={round.id}>
                <h3>{round.round_name}</h3>
                <small>
                  {statusLabels[round.status] || round.status}
                  {round.status === 'open' ? ` — ${countdown(round.ends_at)}` : ''}
                  {round.status === 'preparation' ? ` — ${countdown(round.preparation_ends_at)}` : ''}
                </small>

                {matches
                  .filter(match => match.round_number === round.round_number)
                  .map(match => {
                    const left = participantById.get(match.left_participant_id);
                    const right = participantById.get(match.right_participant_id);
                    const votes = countsByMatch.get(match.id) || {};

                    return (
                      <article className="wc-match" key={match.id}>
                        <div className="wc-match-top">
                          MATCH {match.match_number}
                          {match.needs_admin_decision && <b>ÉGALITÉ</b>}
                        </div>

                        {isAdmin && match.needs_admin_decision && (
                          <div className="wc-tie-actions">
                            <p>Égalité : désigne le participant qualifié.</p>
                            {[left, right].filter(Boolean).map((participant, index) => (
                              <button
                                className="outline small"
                                key={participant.id}
                                disabled={busy}
                                onClick={() => resolveWorldCupTie(match, participant)}
                              >
                                Désigner {participant.display_name || (index === 0 ? "participant gauche" : "participant droite")}
                              </button>
                            ))}
                          </div>
                        )}

                        {[left, right].map((participant, index) => (
                          <div
                            className={`wc-side ${
                              participant && match.winner_participant_id === participant.id
                                ? 'winner' : ''
                            }`}
                            key={index}
                          >
                            {participant ? (
                              <>
                                <img src={participant.image_url} alt="" />
                                <span>
                                  <b>{participant.display_name || 'Participant'}</b>
                                  <small>{countryFlag(participant.country)} {participant.country || 'Pays non précisé'}</small>
                                </span>
                              </>
                            ) : (
                              <span>En attente du qualifié</span>
                            )}

                            {index === 0 && <b>{votes.left_votes || 0} votes</b>}
                            {index === 1 && <b>{votes.right_votes || 0} votes</b>}

                            {participant && round.status === 'open' &&
                              match.status === 'open' &&
                              round.ends_at &&
                              new Date(round.ends_at).getTime() > Date.now() && (
                                <button
                                  className="outline small"
                                  disabled={busy}
                                  onClick={() => voteWorldCup(match, index === 0 ? 'left' : 'right')}
                                >
                                  Voter
                                </button>
                              )}
                          </div>
                        ))}

                        <div className="wc-match-foot">
                          {statusLabels[match.status] || match.status}
                          {match.winner_participant_id && <Crown size={15}/>}
                        </div>
                      </article>
                    );
                  })}
              </section>
            ))}
          </div>

          {selected.status === 'finished' && (
            <section className="wc-champion">
              <Crown size={36}/>
              <h2>CHAMPION DU TOURNOI</h2>
              {champion ? (
                <>
                  <img
                    className="wc-champion-photo"
                    src={champion.image_url}
                    alt={`Photo de ${champion.display_name}`}
                  />
                  <h3>{champion.display_name || 'Champion SNAPARENA'}</h3>
                  <p>{countryFlag(champion.country)} {champion.country || 'Pays non précisé'}</p>
                  <p className="wc-champion-title">
                    {selected.title} — Vainqueur officiel
                  </p>
                </>
              ) : (
                <p>Le tournoi est terminé. Le résultat du match final est indisponible.</p>
              )}
            </section>
          )}
        </>
      )}

      {isAdmin && selected && (
        <section className="wc-admin wc-candidates">
          <h3>CANDIDATS À LA WORLD CUP</h3>
          <p className="muted">
            {registrations.length} inscription(s) reçue(s).
            La sélection définitive de 32 participants sera aléatoire à la clôture.
          </p>

          {registrations.length === 0 ? (
            <p className="muted">Aucune inscription reçue pour le moment.</p>
          ) : (
            <div className="wc-candidate-list">
              {registrations.map(registration => (
                <article className="wc-candidate" key={registration.registration_id}>
                  <img src={registration.image_url} alt="" />
                  <div className="wc-candidate-info">
                    <b>{registration.participant_name || 'Participant'}</b>
                    <span>{registration.country || 'Pays non précisé'}</span>
                    <small>
                      Inscrit le : {formatDate(registration.registered_at)}
                    </small>
                    <small>
                      Statut : {statusLabels[registration.registration_status] || registration.registration_status}
                    </small>
                  </div>
                </article>
              ))}
            </div>
          )}
        </section>
      )}
    </div>
  );
}
