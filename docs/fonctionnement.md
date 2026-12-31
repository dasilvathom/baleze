# Balèze, l'app iPhone

Elle reprend l'[appli web](https://github.com/dasilvathom/macro-tracker) : journal du jour, raccourcis, objectifs par type de jour, moyennes sur 7 jours. Elle lit en plus les étiquettes avec la reconnaissance de texte d'Apple, puis Apple Intelligence si la lecture n'est pas sûre (iOS 27), et compte les pas du jour. Les données sont sur l'iPhone. Elles ne vont ailleurs que si le lien Claude est branché : dans ton dépôt GitHub privé.

## Installer l'app

Il faut un Mac avec Xcode 16 ou plus récent, et un iPhone sous iOS 16 ou plus récent. Un identifiant Apple gratuit suffit.

1. Récupère le dépôt sur le Mac, par exemple avec GitHub Desktop.
2. Ouvre `MacroTracker.xcodeproj` dans Xcode.
3. Dans **Xcode > Settings > Accounts** (dans certaines versions **Apple Accounts**), ajoute ton identifiant Apple.
4. À gauche, clique sur **MacroTracker** tout en haut, puis sur la cible **MacroTracker**, onglet **Signing & Capabilities**. Dans **Team**, choisis ton nom suivi de « (Personal Team) ».
5. Branche l'iPhone au Mac. Sur l'iPhone, accepte de faire confiance à l'ordinateur.
6. En haut de la fenêtre, choisis **Macros avec Santé**, puis ton iPhone.
7. Clique sur ▶.

Au premier lancement, l'iPhone demande deux réglages :

- **Mode développeur** : Réglages > Confidentialité et sécurité > Mode développeur. L'iPhone redémarre.
- **Confiance** : Réglages > Général > VPN et gestion de l'appareil, touche ton identifiant Apple, puis « Faire confiance ».

### Si Xcode refuse Santé

Avec un compte gratuit, Xcode peut afficher une erreur qui parle de **HealthKit**. Choisis alors **Macros sans Santé** en haut de la fenêtre et relance ▶. L'app est la même, mais elle lit les pas avec le podomètre de l'iPhone. Les pas d'une Apple Watch ne sont pas comptés dans ce cas.

### Tous les 7 jours avec un compte gratuit

Apple fait expirer l'app au bout de 7 jours. Rebranche l'iPhone et clique sur ▶ : elle repart, et tes données sont conservées tant que tu ne supprimes pas l'app. Un compte développeur payant évite cette étape.

## Calories des pas

Le poids et la taille viennent de Santé, sauf si tu les corriges dans l'app. Sans Santé, l'app te les demande.

- distance = pas × taille × 0,414
- calories = distance en km × poids en kg × 0,5

C'est une estimation de la marche à plat, en plus de la dépense au repos. Elle ne compte ni la course, ni les côtes, et elle ne change pas les objectifs du jour.

## Calories des séances

Les séances viennent de l'onglet Séances : celles du jour, et celles des 30 derniers jours (les 7 derniers comptent dans les dépenses de « 7 jours », les 30 dans la dépense de base).

- musculation = poids en kg × (1 × heures hors cardio + coût des séries) + 1 kcal par tonne soulevée, avec un plafond de 5 × poids × heures
- coût d'une série, selon les muscles de l'exercice : 0,136 pour un grand mouvement des jambes ou du corps entier (squat, soulevé de terre, presse), 0,068 pour un développé ou un tirage, 0,045 pour un exercice d'isolation, 0,036 pour les abdominaux. À durée égale, plus de séries donnent donc plus de calories
- tapis, course et marche = distance en km × poids × 0,5, ou × 1 au-dessus de 7,2 km/h (la pente n'est pas connue)
- autre cardio (vélo, rameur, elliptique…) = (MET - 1) × poids × durée, et cette durée est retirée de celle de la musculation
- sans aucun détail dans la séance : 2,5 × poids × heures
- les MET viennent du [Compendium of Physical Activities 2024](https://pacompendium.com/conditioning-exercise/), sauf celui de l'isolation. Le rythme habituel de 22 séries par heure et le coût des repos sont des hypothèses : le total reste une estimation
- les pas faits pendant la séance ne sont pas comptés une deuxième fois dans la marche

## Séances

L'onglet Séances a quatre parties :

- Routines : dossiers (fermés au départ, un toucher les ouvre ou les ferme), jour prévu, exercices, séries, poids, fourchette de répétitions, repos, supersets et notes. La carte « Prochaine séance » suit les jours prévus.
- Historique : toutes les séances, à modifier ou supprimer, et les séries par muscle de la semaine.
- Records : le record principal de chaque exercice, du plus récent au plus ancien, avec recherche et filtres. Le détail est sur la fiche.
- Analyse : la situation actuelle, quoi faire cette semaine et sur 4 à 8 semaines. Tout est calculé sur l'iPhone à partir des repas, des pesées, des pas et des séances. Aujourd'hui n'est jamais jugé. En sèche, un poids stable ne fait pas conseiller moins de calories avec moins de 21 jours notés, ou si les calories viennent de remonter. Un total par jour est gardé 180 jours (`suivi.json`), à part du journal.

La liste complète des exercices, avec recherche, filtres et création, s'ouvre en ajoutant un exercice à une routine ou à une séance. Les fiches s'ouvrent depuis Records, une routine ou une séance.

« Commencer » lance une routine, « Séance libre » une séance vide, « Refaire cette séance » une séance passée. La séance en cours est écrite à chaque changement dans son propre fichier et revient telle quelle si l'app est fermée. Le repos suit l'heure de fin, avec une notification quand l'app n'est pas à l'écran.

Pendant la séance, les flèches de l'exercice en cours proposent jusqu'à quatre remplaçants si la machine est prise : mêmes muscles et même type de mouvement d'après RepDB, jamais un exercice déjà dans la séance, ceux déjà faits d'abord. Tout est calculé sur l'iPhone (`Core/Gym/Replacement.swift`). Le poids vient de la dernière fois, ramené aux reps visées ; après 45 jours, il suit les progrès des autres exercices du même muscle. Un exercice jamais fait reçoit un poids prudent, « à essayer », et sa première série corrige les suivantes. Les séries cochées restent à l'ancien exercice. La routine ne change que si « Mettre à jour la routine » est choisi à la fin. « Faire plus tard » passe à l'exercice suivant ; celui-ci revient après les autres.

Dans Historique, « Bilan du mois » compare un mois au précédent (le mois en cours, jusqu'au même jour) et « Graphiques » montre séances, durée, volume, séries et silhouette par semaine ou par mois. La fiche d'un exercice a sa courbe et ses records.

En fin de séance, quand toutes les séries normales d'un exercice de la routine atteignent le haut de la fourchette, l'app propose la charge suivante. La routine ne change que si la proposition est acceptée. Réglages > Repos et séries permet de l'éteindre.

Dans Réglages > Objectifs, deux objectifs se lient, repos et séance. Chaque matin, l'objectif de la paire suit les routines prévues ; terminer une séance fait passer la journée à l'objectif de séance. Sans paire, rien ne bouge.

Les séances et routines reprises de Hevy avant le retrait de ce lien (29 décembre 2026) sont conservées. Leurs identifiants (« hevy » dans les fichiers) servent encore au calcul des calories et aux images : ne pas les changer. L'app ne contacte plus Hevy.

Tout est dans un fichier à part du journal. Une séance n'est comptée qu'une fois dans « Dépensé » ; si elle est modifiée ou supprimée dans Balèze, « Dépensé » suit.

« Lien Claude » (Réglages) échange les routines avec Claude par un dépôt GitHub privé : l'app lit `routines.json` à son ouverture et envoie les séances, un fichier par mois. Elle refuse un dépôt public. Un fichier avec une erreur est refusé en entier, et une routine changée des deux côtés n'est jamais remplacée sans demander. La clé reste dans le trousseau de l'iPhone. Le format est écrit par l'app dans le README du dépôt privé. Sans ce lien, tout marche pareil.

L'app envoie aussi le suivi par jour (`suivi/AAAA-MM.json`) et lit l'avis de Claude (`analyse.json`), montré au-dessus du calcul. Un nouvel avis met une pastille sur Séances et Analyse. App fermée, iOS lui laisse vérifier de temps en temps et elle envoie une notification (Réglages > Notification des avis de Claude). Le simulateur ne sait pas lancer cette tâche : elle ne se vérifie que sur un iPhone.

« Nouvelle analyse » (Séances > Analyse) envoie les données en attente, puis appelle une tâche Claude (`Core/Gym/AnalysisCall.swift`), une seule fois et sans aucune donnée. L'adresse et la clé de la tâche se collent dans Réglages > Lien Claude et restent dans le trousseau. L'app relit ensuite `analyse.json` pendant 20 minutes au plus.

Quand le lien Claude est branché, une sauvegarde de toute l'app, sans aucune clé, part toute seule dans le dépôt privé (`sauvegarde/baleze.json`) quand on quitte l'app, si quelque chose a changé. L'historique du dépôt garde les anciennes, et « Restaurer depuis GitHub » les relit : le fichier est vérifié en entier avant de remplacer quoi que ce soit, et la dernière restauration peut s'annuler. Une app neuve ou vidée ne remplace jamais la sauvegarde du dépôt sans demander.

« Séances dans Santé » (variante Santé, éteint au départ) y écrit les séances faites dans Balèze, jamais celles reprises de Hevy. Une séance modifiée ou supprimée l'est aussi dans Santé.

À partir d'iOS 16.1, la série, le repos en cours et le temps écoulé depuis le début de la séance s'affichent sur l'écran verrouillé (extension `EcranVerrouille`). À partir d'iOS 17, des boutons terminent la série avec le nombre de reps touché (bas, milieu et haut de la fourchette : 8, 10, 12 pour 8 à 12 ; sans fourchette, le nombre prévu ou celui de la dernière fois, 2 de moins et 2 de plus ; « Série faite » seul pour une durée ou une distance) et règlent le repos sans ouvrir l'app (`LiveButtonIntent`). App fermée, iOS ne rafraîchit la carte que 2 minutes au moins après son dernier changement : après un repos plus court, « Passer » fait revenir les boutons de la série.

Les exercices, consignes et images viennent de [RepDB](https://repdb.co) (Exercise data by RepDB). La licence interdit de les republier : l'app les télécharge sur l'iPhone et les garde pour marcher sans internet. Les traductions sont dans `MacroTracker/Prive/exercices-fr.json`, ignoré par git : ne jamais l'ajouter, ce dépôt est public. L'app en garde une copie sur l'iPhone, donc une version compilée sans ce fichier conserve le français.

## Dépense calorique (TDEE)

C'est la dépense totale d'une journée habituelle. L'app te demande ton sexe et ton année de naissance.

- métabolisme de base (Mifflin-St Jeor) = 10 × poids en kg + 6,25 × taille en cm - 5 × âge, puis + 5 pour un homme ou - 161 pour une femme
- niveau d'activité = 1,4 (travail assis) + calories moyennes par jour des pas et des séances sur 30 jours / métabolisme de base
- dépense de base = métabolisme de base × niveau d'activité

Vérifié le 23/12/2026 avec des sources publiées :

- Mifflin-St Jeor est l'équation la plus fiable parmi celles comparées, mais elle se trompe de plus de 10 % pour [environ une personne sur cinq](https://pubmed.ncbi.nlm.nih.gov/12963943/)
- la [FAO](https://www.fao.org/4/Y5686e/y5686e07.htm) (tableau 5.1) donne 1,53 pour un employé de bureau qui marche une heure par jour. En remplaçant la marche, le ménage et la cuisine par du temps assis, il reste 1,38 : le 1,4 ne compte donc presque pas de pas, et il n'y a pas de seuil de pas à retirer
- une [étude sur 11 hommes](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC3245484/) donne 1,42 pour 9 000 pas en chambre fermée et 1,73 pour 10 000 pas dans la vie courante. L'app donne environ 1,55, entre les deux

Le « Bilan du jour » montre la dépense d'aujourd'hui : métabolisme de base × 1,4 pour la journée entière, plus les pas et la séance du jour. Elle monte au fil de la journée (pas relus chaque minute quand l'app est ouverte, séances à chaque retour dans l'app).

Le déficit ou le surplus du jour = calories des aliments notés - dépense d'aujourd'hui. « 7 jours » fait le même calcul pour chaque jour passé (métabolisme de base × 1,4 + pas et séances de ce jour), sauf les jours sans aliment noté ou sans pas connus.

Dans Réglages, « Période en cours » choisit les couleurs du déficit et du surplus : déficit en vert en sèche, surplus en vert en prise de masse, écart de 100 kcal au plus en vert en équilibre. Ce choix règle aussi l'objectif Auto et l'analyse, mais ne change ni les autres objectifs ni les types de jour.

## Objectifs

Chaque type de jour a ses objectifs (huit au départ). Dans Réglages > Objectifs, touche une carte pour changer ses valeurs, la renommer ou la supprimer, sauf la dernière. L'interrupteur choisit les objectifs proposés dans « Aujourd'hui ».

L'objectif « Auto » se choisit sur l'accueil, avec le type de jour : calories calculées d'après la dépense prévue du jour (base assise, pas faits et pas habituels du reste de la journée, séance faite ou prévue), moins 15 % en sèche, égales à la dépense en équilibre, plus 8 % en prise de masse, jamais sous le métabolisme de base. Un jour fini garde l'objectif de sa vraie dépense. Les paires d'objectifs ne s'appliquent pas. Règle et constantes : `Core/AutoGoal.swift`.

Ce sont des repères affichés à part : la moyenne des 30 jours n'entre pas dans le chiffre du jour, et ils ne changent ni les objectifs ni les moyennes. Sans Santé, l'iPhone ne garde que 7 jours de pas.

## Poids

« 7 jours » affiche en dernier les pesées de Santé sur les 7 et les 30 derniers jours, aujourd'hui compris. Chaque jour pesé compte autant, même avec plusieurs pesées. Ces chiffres ne servent pas aux calculs de calories. La carte indique la date de la dernière pesée. Santé est relue à chaque ouverture de l'écran et à chaque retour dans l'app.

- moyenne : un tiret signifie qu'il n'y a aucune pesée
- kilos pris ou perdus : écart entre le premier et le dernier jour pesé, sur la droite qui passe au plus près de toutes les pesées (régression linéaire). Il faut au moins 3 jours pesés, qui couvrent au moins la moitié de la période
- tendance : stable en dessous de 0,3 kg, sinon hausse ou baisse

## Pour modifier le code

- `MacroTracker/Core` : calculs, historique et lecture d'étiquette. Se teste avec `swift test`.
- `MacroTracker/App` : écrans, enregistrement, pas. `Seances` contient l'onglet Séances.
- `MacroTracker/Core/Gym` : séances et calculs par muscle.
- Essayer l'onglet Séances dans le simulateur : arguments `-essai`, avec `-essai-neuf` pour repartir de zéro, `-essai-seances` ou `-seances-130` en plus pour des séances d'essai, ou `-sans-internet`. Les données d'essai sont dans des fichiers séparés.
- Essayer le lien Claude sans GitHub : avec `-essai`, dépôt `essai/prive` et clé `essai`. `-github-claude` simule un changement de Claude, `-github-invalide` un fichier coupé, `-essai-neuf -github-garde` une app neuve face à un dépôt déjà rempli.
- `UITests` : parcours dans le simulateur, à lancer sur le Mac.
- À chaque version installée, mettre à jour la date de `MacroTracker/App/AppInfo.swift`. Le numéro de version ne change que sur demande.
- L'app d'avant son changement de nom (Kalo 1.6) est à l'étiquette git `kalo-1.6`.
