# Tests GitHub avant l'étape (c) de enacit4r-contrib 0.10.0

Ce dépôt sert aux 5 tests de la note de design (`docs/research/design-1.0.md`,
section « What is tested, and what to test before step (c) »). Il ne contient
pas de vraies données. Supprime-le à la fin, avec l'App de test.

- `scripts/app.sh` : ce que fait l'App, avec les mêmes appels API que la
  librairie (un tree, un commit, puis la branche avance, jamais en force).
- `.github/workflows/app.yml` : lance `app.sh` avec le token de l'App.
- `run.sh` : lance `app.yml` depuis ton terminal, attend, et affiche le résultat.
- `.github/workflows/ci.yml` : la CI des contributions.
- `.github/workflows/refresh.yml` : le workflow de la note, avec un `echo` à la
  place de l'action et 2 minutes d'attente au lieu de 10.

Toutes les commandes se lancent depuis ce dossier.

## 0. Mise en place (15 min)

1. Pousse le dépôt, en public (Actions et rulesets gratuits) :

   ```sh
   gh repo create contrib-refresh-test --public --source . --push
   ```

2. Crée une GitHub App de test sur ton compte : Settings, Developer settings,
   GitHub Apps, New GitHub App.
   - Nom : `contrib-refresh-test-pierre` (34 caractères max, unique).
   - Homepage URL : l'URL du dépôt.
   - Webhook : décoche Active.
   - Repository permissions : Contents en Read and write, Pull requests en
     Read and write, Metadata en Read-only. **Rien d'autre, surtout pas
     Workflows** : c'est ce que le test 2 vérifie.
   - Where can this GitHub App be installed : Only on this account.
   - Create GitHub App.
3. Sur la page de l'App : copie le **Client ID**, puis Generate a private key
   (le navigateur télécharge un `.pem`).
4. Install App, puis Only select repositories, choisis `contrib-refresh-test`.
5. Donne les deux valeurs au dépôt, puis efface la clé :

   ```sh
   gh variable set CONTRIB_APP_CLIENT_ID --body "<Client ID>"
   gh secret set CONTRIB_APP_PRIVATE_KEY < ~/Downloads/<nom>.private-key.pem
   rm ~/Downloads/<nom>.private-key.pem
   ```

6. Vérifie que tout marche :

   ```sh
   ./run.sh open-pr
   ```

   Attendu : `Opened #1: https://github.com/...`. La CI tourne sur la PR #1.
   C'est le cas connu (une PR ouverte par l'App), il marche déjà chez eesd.

## Test 1 : un commit de l'App relance la CI (bloquant)

```sh
./run.sh push-commit 1
gh pr checks 1
```

- **Réussi si** une nouvelle CI tourne sur le nouveau commit, toute seule.
  Sur la page de la PR, il n'y a pas de bouton « Approve workflows to run ».
- **Raté si** la CI ne part pas, ou attend un clic. Alors on arrête et on
  revoit le design.

## Test 2 : le refresh quand un workflow a changé sur main (bloquant)

1. Change un workflow sur `main` (c'est toi qui pousses, pas l'App) :

   ```sh
   sed -i 's/version 1/version 2/' .github/workflows/ci.yml
   git commit -am "Change the CI" && git push
   ```

2. Fais le refresh de la PR #1 avec l'App :

   ```sh
   ./run.sh refresh 1
   ```

- **Réussi si** `#1: refreshed, ... -> ...` et `OK`. La PR #1 a un commit
  « Refresh of #1 on main » avec deux parents, et la CI tourne dessus toute
  seule (son log dit « version 2 »). Ça valide aussi le test 1 pour un refresh.
- **Raté si** GitHub refuse, avec un message du genre « refusing to allow a
  GitHub App to create or update workflow ... without `workflows`
  permission ». Copie le message exact. **Ne donne pas la permission
  Workflows à l'App.**

## Test 3 : le délai s'annule bien

Il faut aller vite : chaque push sur `main` attend 2 minutes.

```sh
git commit --allow-empty -m "Merge 1" && git push
git commit --allow-empty -m "Merge 2" && git push
gh workflow run refresh.yml -f number=1
```

Puis, après 3 minutes :

```sh
gh run list --workflow refresh.yml --limit 3
```

- **Réussi si** le run de « Merge 1 » est `cancelled`, celui de « Merge 2 »
  est `success` (il a attendu 2 minutes), et le run à la main est `success`
  tout de suite, sans attendre.
- **Raté si** le run à la main a annulé le run de « Merge 2 », ou l'inverse.

## Test 5 : les limites de GitHub avec 25 contributions

On le fait avant le test 4, car le test 4 protège `main`.

```sh
./run.sh close-all
./run.sh open-many 25          # environ 2 minutes
git commit --allow-empty -m "Merge" && git push
./run.sh refresh-all
```

- **Réussi si** la fin dit `Pass done in ... s: 25 fine, 0 failed`, sans
  « secondary rate limit » ni erreur 403 ou 429. Note la durée et la ligne
  `Requests left`.
- Regarde aussi les 25 CI : `gh run list --workflow ci.yml --limit 30`.
  Note si certaines attendent longtemps.
- Puis `./run.sh close-all`.

## Test 4 : les approbations après un refresh

1. Settings, Rules, Rulesets, New branch ruleset :
   - Name `main`, Enforcement status Active.
   - Bypass list : Add bypass, Repository admin (pour pouvoir encore pousser
     sur `main` toi-même).
   - Target branches : Include default branch.
   - Coche « Require a pull request before merging », Required approvals 1.
     **Laisse décochée** « Dismiss stale pull request approvals when new
     commits are pushed ».
2. Ouvre une PR, approuve-la, fais bouger `main`, puis refresh :

   ```sh
   ./run.sh open-pr                       # note le numéro, ici N
   gh pr review N --approve
   git commit --allow-empty -m "Merge" && git push
   ./run.sh refresh N
   gh pr view N --json reviewDecision
   ```

3. Coche maintenant « Dismiss stale pull request approvals when new commits
   are pushed » dans le ruleset. Refais le point 2 avec une nouvelle PR.

- **Résultat** : pour chaque cas, `reviewDecision` après le refresh
  (`APPROVED` ou `REVIEW_REQUIRED`).

## Résultats

Recopie ceci, rempli, à Claude ou dans la note :

```text
Date :
Test 1 (CI sur un commit de l'App) : ok / raté. Détail :
Test 2 (refresh avec un workflow changé sur main) : ok / raté. Message :
Test 3 (délai) : run « Merge 1 » = ..., « Merge 2 » = ..., run à la main = ...
Test 4 (approbations) : sans dismiss = ..., avec dismiss = ...
Test 5 (25 contributions) : ... fine, ... failed, en ... s. Requests left : ...
```

## À la fin

```sh
gh repo delete contrib-refresh-test
```

Puis supprime l'App : Settings, Developer settings, GitHub Apps, l'App,
Advanced, Delete GitHub App.

## Si ça ne marche pas

- `run.sh` affiche le run d'avant : relance-le. GitHub a mis plus de 5
  secondes à lister le nouveau run.
- `FAILED` sur tout : regarde `gh run view <id> --log-failed`. Souvent le
  Client ID ou la clé sont faux, ou l'App n'est pas installée sur le dépôt.
