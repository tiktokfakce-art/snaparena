# CONFIGURATION DES COMPTES — SNAPARENA

## 1. Fichier d'environnement
À la racine, crée `.env.local` en copiant `.env.example`.

Les quatre valeurs sont fournies par tes propres comptes Supabase et Cloudinary. Ne les envoie pas dans une conversation et ne les publie pas sur GitHub.

## 2. Supabase
- Créer un projet.
- Récupérer Project URL et la clé publique (anon/publishable).
- Exécuter `supabase/schema.sql` dans SQL Editor.
- Ajouter l'URL locale dans Auth > URL Configuration > Redirect URLs.

## 3. Cloudinary
- Créer un upload preset en mode Unsigned.
- Pour un lancement public, configure des restrictions adaptées au preset (formats, taille, dossier) et surveille l'utilisation.

## 4. Ce qui reste à construire avant une vraie ouverture publique
- Tableau de bord admin/jury et gestion sécurisée des rôles.
- Création des duels à partir de participations approuvées.
- Pages de défis et profils alimentées en direct par la base.
- Agrégation des scores, fermeture des votes et publication des gagnants côté serveur.
- Vérification robuste des votants invités, CAPTCHA, limitation de fréquence et détection d'abus.
- Tests de sécurité RLS et tests sur plusieurs appareils.
