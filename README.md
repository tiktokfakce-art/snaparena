# SNAPARENA — Your Style. Your Arena.

Starter web responsive de SNAPARENA, pensé pour Android, iPhone, tablette et ordinateur.

## Contenu déjà préparé
- Interface Street Style noir / blanc / vert électrique / orange.
- Navigation Accueil, Défis, Duels, Classement, À propos et Mon profil.
- Page Défis reliée à Supabase : affichage des challenges publiés, catégories, descriptions, dates et statuts.
- Formulaire de participation qui associe la photo au challenge sélectionné.
- Formulaires d'inscription et connexion Supabase Auth.
- Envoi de photos vers Cloudinary avec preset unsigned.
- Script SQL initial pour profils, défis, participations, duels et votes.
- Garde-fou base de données : une adresse e-mail ne peut voter qu'une fois par duel.

## Démarrer dans Termux (Android)
1. Décompresse le ZIP dans un dossier accessible.
2. Ouvre le dossier `SNAPARENA` dans VSCodroid.
3. Dans Termux, va dans le dossier. Exemple si le dossier est dans Download :
   ```bash
   cd ~/storage/downloads/SNAPARENA
   npm install
   npm run dev -- --host 0.0.0.0
   ```
4. Ouvre Chrome à l'adresse `http://127.0.0.1:5173`.
5. Laisse Termux ouvert pendant que tu testes le site.

Si le dossier est ailleurs, adapte seulement le chemin du `cd`. Sur ordinateur : `npm install` puis `npm run dev`, et ouvre l'URL indiquée par Vite.

## Connecter Supabase
1. Crée ton projet Supabase.
2. Dans **Project Settings > API**, récupère Project URL et la clé publique `anon` (ou publishable).
3. Dans le dossier du projet, copie `.env.example` en `.env.local`.
4. Remplace les valeurs par tes propres valeurs :
   ```env
   VITE_SUPABASE_URL=https://....supabase.co
   VITE_SUPABASE_ANON_KEY=ta_cle_publique
   ```
5. Dans Supabase, ouvre **SQL Editor > New query**, copie tout `supabase/schema.sql`, puis exécute-le.
6. Dans **Authentication > URL Configuration**, ajoute `http://127.0.0.1:5173` aux Redirect URLs pendant les tests.
7. Vérifie la confirmation par e-mail dans **Authentication > Providers > Email**.

## Connecter Cloudinary
1. Crée ton compte Cloudinary.
2. Dans **Settings > Upload > Upload presets**, crée un preset en mode **Unsigned**.
3. Copie le Cloud name et le nom du preset dans `.env.local` :
   ```env
   VITE_CLOUDINARY_CLOUD_NAME=ton_cloud_name
   VITE_CLOUDINARY_UPLOAD_PRESET=ton_preset_unsigned
   ```
4. Redémarre Vite après chaque modification du `.env.local` (Ctrl+C puis `npm run dev`).

## Sécurité — à lire avant le lancement public
- Ne partage jamais le fichier `.env.local` et n'ajoute jamais de clé `service_role` dans le navigateur.
- La clé publique Supabase peut être utilisée dans le navigateur avec les règles RLS activées.
- Le SQL donne une base de départ, pas une sécurité complète de production. Les politiques d'administration, la modération, les limites de vote, la protection anti-bot/CAPTCHA et l'audit anti-fraude doivent être renforcés avant l'ouverture publique.
- Le vote public par e-mail utilise le lien OTP Supabase : la personne doit confirmer l'adresse e-mail. L'unicité est contrôlée par la contrainte `(duel_id, voter_email)` en base.
- Un e-mail vérifié n'identifie pas une personne unique : une personne peut posséder plusieurs adresses.
- Les pages Duels et Classement lisent les duels, les votes et les victoires réels dans Supabase. Aucun duel ou classement fictif n’est affiché. Le panneau admin permet de créer un duel à partir de deux photos validées et de publier son gagnant. Les votes sont rechargés après chaque vote confirmé (pas encore de diffusion temps réel instantanée).
- Le formulaire d'envoi de photo utilise Cloudinary et enregistre ensuite la participation dans Supabase. Les entrées sont créées en `pending` et nécessitent une validation admin avant publication.

## Dépannage
- `npm: command not found` : installe Node.js dans Termux (`pkg install nodejs-lts`) puis relance Termux.
- Port occupé : arrête l'ancien serveur avec `Ctrl+C` ou lance `npm run dev -- --port 5174`.
- Les changements `.env.local` ne s'appliquent pas : arrête puis relance le serveur.
- Si l'e-mail de confirmation ne revient pas, vérifie les spams et les paramètres SMTP/Auth de ton projet Supabase.

## Gestion des administrateurs (fondateur)

La mise à jour ajoute une rubrique réservée au compte `founder` dans le panneau d'administration. Pour l'activer, exécuter une seule fois `supabase/admin-management-migration.sql` dans Supabase SQL Editor. Ensuite, le fondateur peut ajouter comme administrateur l'adresse e-mail d'un compte SNAPARENA déjà créé, ou retirer ses droits (le compte redevient `member`). Le rôle `founder` ne peut pas être modifié depuis cette interface.

Voir `ADMIN-MANAGEMENT-INSTALLATION.txt` pour les étapes d'installation.


## Duels et classement réels
1. La migration `supabase/duel-results-migration.sql` ajoute le gagnant, la date de clôture, la fonction de publication et la vue du classement. Si elle a déjà été exécutée avec succès, ne la relance pas nécessairement.
2. Exécute une fois `supabase/duel-admin-create-policy.sql` dans Supabase SQL Editor pour autoriser uniquement les admins/fondateur à créer des duels depuis le panneau.
3. Dans Administration, valide d'abord au moins deux photos, puis crée un duel avec ces deux photos.
4. Après le duel, sélectionne le gagnant dans « Résultats des duels ». Le classement est calculé par nombre de victoires publiées (aucun score artificiel).
5. Les compteurs de votes sont issus de la table `votes`. Ils se rechargent après un vote confirmé et au chargement de la page.

Le vote sans mot de passe utilise le lien de vérification e-mail Supabase OTP. L'utilisateur n'a pas à remplir un profil ni choisir un mot de passe, mais Supabase crée/associe une identité Auth pour vérifier l'adresse.


## Battles collectifs à élimination directe (mise à jour décembre 2026)

Cette version conserve les duels individuels et ajoute un menu **Battles** pour les tournois collectifs. Depuis l'administration, sélectionnez plusieurs photos approuvées, créez un battle, puis publiez les gagnants des confrontations pour les qualifier au tour suivant. Le tableau gère les exemptions lorsque le nombre de participants n'est pas une puissance de deux.

Avant d'utiliser cette fonctionnalité, exécutez une seule fois `supabase/battle-tournaments-migration.sql` dans Supabase > SQL Editor. Ne relancez pas les anciennes migrations déjà appliquées.
