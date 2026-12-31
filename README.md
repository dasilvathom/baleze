# Balèze

**App iPhone de suivi des macros et de la musculation, en SwiftUI, développée avec Claude Code.**

> *English summary: a native iOS app (SwiftUI, iOS 16+) that tracks macros and strength workouts. It reads nutrition labels on device and drives the workout from the Lock Screen. I am a senior Android developer. I scoped, directed and tested this project; the Swift code was written by Claude Code.*

<p align="center">
  <img src="docs/demo/baleze-demo.gif" width="280" alt="Démonstration : l'accueil, une étiquette lue et ajoutée, une séance, le minuteur sur l'écran verrouillé, puis les graphiques et la silhouette">
</p>
<p align="center"><a href="docs/demo/baleze-demo.mp4">Voir la vidéo en meilleure qualité</a></p>

<table>
  <tr>
    <td><img src="docs/captures/seance.png" width="190" alt="Séance en cours, avec le minuteur de repos et un record"></td>
    <td><img src="docs/captures/ecran-verrouille.png" width="190" alt="Repos en cours sur l'écran verrouillé, avec trois boutons"></td>
    <td><img src="docs/captures/etiquette.png" width="190" alt="Valeurs lues sur une étiquette nutritionnelle"></td>
    <td><img src="docs/captures/silhouette.png" width="190" alt="Séries par muscle, sur une silhouette"></td>
  </tr>
  <tr>
    <td align="center">Séance à la salle</td>
    <td align="center">Écran verrouillé</td>
    <td align="center">Étiquette lue</td>
    <td align="center">Séries par muscle</td>
  </tr>
</table>

<sub>Vidéo et captures du simulateur, avec des données d'essai.</sub>

## Pourquoi ce projet

Je notais mes repas dans une appli et mes séances dans une autre. Je voulais que l'une tienne compte de l'autre : une séance change la dépense du jour, donc l'objectif de calories.

Je suis développeur Android. Ce projet me sert aussi à me former au développement avec un agent de code, sur une plateforme qui n'est pas la mienne.

## Ce que fait l'app

- **Repas** : journal du jour, raccourcis, objectifs par type de jour, bilan sur 7 jours.
- **Étiquettes** : une photo suffit pour remplir les valeurs, sans rien envoyer sur internet.
- **Séances** : routines, supersets, minuteur de repos, historique, records, graphiques et conseil de charge.
- **Écran verrouillé** : terminer une série en touchant le nombre de reps, et régler le repos sans ouvrir l'app (iOS 17 et plus).
- **Objectif Auto** : calories du jour calculées d'après la dépense prévue, les pas et la séance.
- **Analyse** : un bilan calculé sur l'iPhone et, si on le branche, un avis écrit par Claude.

## Architecture

```mermaid
flowchart LR
    subgraph iPhone
        UI["App<br/>écrans SwiftUI et stores"] --> Core["Core<br/>calculs et règles, sans interface"]
        UI --> Files[("Fichiers JSON<br/>sur l'iPhone")]
        UI --> Lock["Extension<br/>écran verrouillé"]
        UI --> Sante["Santé<br/>pas, poids, séances"]
    end
    UI <-->|"facultatif"| Repo[("Dépôt GitHub privé<br/>de l'utilisateur")]
    Claude["Tâche Claude"] <--> Repo
```

- `MacroTracker/Core` contient les calculs et les règles. Il se teste seul avec `swift test`, sans simulateur.
- `MacroTracker/App` contient les écrans et les stores (`ObservableObject`, `@MainActor`), l'équivalent des ViewModels sur Android.
- `EcranVerrouille` est l'extension Live Activity.
- Il n'y a aucune dépendance externe : seulement les frameworks d'Apple.
- Le projet Xcode garde son nom d'origine, `MacroTracker`.

## Quatre choix techniques

**1. Lire une étiquette, puis douter du résultat.** Vision reconnaît le texte, puis des règles retrouvent les colonnes et les valeurs. Si le résultat n'est pas sûr, l'image est relue agrandie. En dernier recours, le modèle d'Apple Intelligence la relit sur l'iPhone (iOS 27). L'utilisateur vérifie toujours avant d'ajouter.
[`LabelVision.swift`](MacroTracker/Core/LabelVision.swift) · [`LabelParser.swift`](MacroTracker/Core/LabelParser.swift) · [`LabelAI.swift`](MacroTracker/Core/LabelAI.swift)

**2. Laisser une IA modifier des données sans risque.** Claude propose des routines dans un fichier JSON. L'app refuse en entier un fichier invalide. Elle compare trois versions (la sienne, celle du dépôt et la dernière commune) et demande quoi garder en cas de conflit.
[`ClaudeRepo.swift`](MacroTracker/Core/Gym/ClaudeRepo.swift) · [`ClaudeFormat.swift`](MacroTracker/Core/Gym/ClaudeFormat.swift)

**3. Ne jamais perdre une séance.** Chaque série est enregistrée dès qu'elle est cochée. Le repos est calculé depuis son heure de fin : il reste juste si iOS ferme l'app.
[`LiveWorkout.swift`](MacroTracker/Core/Gym/LiveWorkout.swift) · [`LiveStore.swift`](MacroTracker/App/Seances/LiveStore.swift)

**4. Garder les données chez l'utilisateur.** Il n'y a ni serveur ni compte. Les clés restent dans le trousseau de l'iPhone. L'app refuse d'envoyer quoi que ce soit dans un dépôt public.
[`Secret.swift`](MacroTracker/App/Secret.swift) · [`RepoBackup.swift`](MacroTracker/Core/Gym/RepoBackup.swift)

## Comment j'ai travaillé avec l'IA

Claude Code a écrit le code Swift. Mon rôle a été de cadrer, de choisir et de vérifier :

1. **Cadrer** : décrire le besoin, trier les fonctions une par une, écarter ce qui ne servait pas.
2. **Comparer** : demander plusieurs maquettes avant le code, puis en choisir une.
3. **Découper** : la musculation a été livrée en quatre étapes, chacune avec ses tests et ses captures.
4. **Contrôler** : des captures à relire avant d'installer, des règles de travail écrites pour l'agent, et un contrôle automatique qui bloque un `git push` contenant une clé.
5. **Corriger** : un audit du code, le 30 décembre 2026, a donné huit points, tous corrigés.

## Tests

- 134 tests unitaires sur les calculs, les formats, la synchronisation et la lecture d'étiquettes.
- 35 parcours d'interface dans le simulateur.
- 17 étiquettes simulées (photo en biais, ombre, fond foncé, colonnes décalées). Le test exige au moins 95 % de valeurs justes.

Les tests se lancent sur Mac, avec `swift test` et depuis Xcode. Il n'y a pas d'intégration continue sur ce dépôt.

## Essayer

Il faut un Mac avec Xcode 16 ou plus récent. L'app n'est pas sur l'App Store.

1. Ouvrir `MacroTracker.xcodeproj` et choisir le schéma **Macros sans Santé**.
2. Dans **Product > Scheme > Edit Scheme > Run > Arguments**, ajouter `-essai`, `-essai-neuf` et `-seances-130` pour avoir des séances fictives.
3. Lancer dans un simulateur.

Installation sur un iPhone, formules de calcul et sources : [docs/fonctionnement.md](docs/fonctionnement.md).

## Limites

- L'interface est seulement en français.
- Les calories dépensées sont des estimations. Les formules et leurs sources sont dans la documentation.
- L'avis de Claude demande un abonnement et un dépôt GitHub privé. Le reste de l'app marche sans.

## Crédits

Données d'exercices : [RepDB](https://repdb.co) (Exercise data by RepDB), téléchargées par l'app et absentes de ce dépôt.
