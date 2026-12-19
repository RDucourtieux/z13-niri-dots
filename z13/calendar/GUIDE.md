# Calendrier Google dans le dashboard

Le panneau calendrier (clic sur la carte calendrier du dashboard, ou
`qs ipc call shell calendar`) lit et modifie ton Google Agenda. vdirsyncer en
garde une copie locale dans `~/.local/share/calendars/google/`, synchronisée
toutes les 5 minutes, à l'ouverture du panneau et après chaque modification.

Google demande que chaque utilisateur crée sa propre « clé d'application » : c'est
gratuit, ça se fait une fois, en une dizaine de clics.

## 1. Créer la clé dans la console Google Cloud

1. Ouvre <https://console.cloud.google.com/> avec ton compte Google.
2. En haut, menu des projets → **Nouveau projet** → nom : `calendrier-pc` →
   **Créer**, puis sélectionne ce projet.
3. Menu ☰ → **API et services** → **Bibliothèque** → cherche **CalDAV API** →
   **Activer**.
4. Menu ☰ → **API et services** → **Écran de consentement OAuth** (ou
   « Google Auth Platform ») → **Commencer** :
   - nom de l'application : `calendrier-pc`, adresse d'assistance : la tienne ;
   - audience : **Externe** ;
   - coordonnées : ton adresse ; accepte et **Créer**.
5. Dans **Audience** : ajoute ton adresse dans les **utilisateurs test**, puis
   clique **Publier l'application** → **Confirmer**. Le statut doit être
   **En production**.
   *Important : en statut « Test », Google te déconnecte tous les 7 jours.*
   Google affichera « application non validée » lors de l'autorisation : c'est
   normal, c'est ta propre application (Paramètres avancés → Accéder à
   calendrier-pc).
6. **Clients** (ou **Identifiants**) → **Créer un client** → type
   **Application de bureau** → nom `vdirsyncer` → **Créer** → **Télécharger le
   JSON**.
7. Range ce fichier ici (et nulle part dans git) :

   ```bash
   mkdir -p ~/.config/vdirsyncer && mv ~/Téléchargements/client_secret_*.json ~/.config/vdirsyncer/google-client.json
   ```

## 2. Installer

```bash
~/dotfiles/z13/install-calendar.sh
```

Le script installe vdirsyncer (mot de passe sudo), te demande ton adresse,
ouvre le navigateur pour autoriser l'accès, puis te demande pour chaque agenda
douteux s'il est à toi. Les agendas des autres (jours fériés, agendas partagés)
sont en lecture seule, avec un cadenas dans le panneau.

## Dépannage

- **« Reconnect Google »** en bas du panneau : l'autorisation a expiré ou a été
  retirée. Lance `~/dotfiles/z13/install-calendar.sh --reconnect`.
- **« Offline »** : pas de réseau ; tes modifications partent à la prochaine
  synchro réussie.
- **« 1 change replaced by Google — copy kept »** : le même événement a été
  modifié sur le PC et ailleurs ; la version de Google a gagné, la tienne est
  dans `~/.local/share/calendars/conflicts/`.
- Synchro à la main : `python3 ~/.config/quickshell/utils/calendar_helper.py sync`
  (ou clic sur l'état de synchro en bas du panneau).
- Nouvel agenda créé sur Google : relance `install-calendar.sh`.
