<p align="center"><img src="design/logo.png" width="128" alt="Logo d'Orboros : un serpent de métal qui se mord la queue, aux segments lumineux des quatre couleurs"></p>

<p align="center"><sub><b>Français</b> · <a href="README.en.md">English</a></sub></p>

# Orboros

Une app Mac pour composer ta propre équipe d'IA et lui déléguer un projet. Tu envoies un message dans un salon : elles en discutent, se partagent les tâches, relisent le travail des autres et te livrent le résultat.

**[Télécharger Orboros](https://github.com/Andre27aj/Orboros/releases/latest/download/Orboros.zip)** (macOS 14 ou plus, Apple Silicon et Intel)

![Le salon : la conversation à gauche, une tranche de console par membre à droite](design/capture-salon.png)

## Compose ton équipe

Autant d'équipes que tu veux, jusqu'à 8 membres chacune. Pour chaque membre, tu choisis son nom, son rôle, son IA, son modèle, sa couleur, son symbole, et ce qu'il peut faire : rédiger, créer des fichiers, créer ou diriger des images, relire, donner son avis. Tu choisis aussi qui est le chef.

Dans un salon, clique sur un membre pour changer son IA ou le mettre au repos, ou ajoute une IA : ça ne change que ce salon.

![L'écran Équipes](design/capture-equipes.png)

| IA | Ce qu'il faut |
|---|---|
| **Claude** (Haiku, Sonnet, Opus, Fable) | [Claude Code](https://claude.com/claude-code), connecté à ton compte |
| **Gemini**, avec les images Nano Banana | Google Chrome connecté à [Gemini](https://gemini.google.com), l'extension Claude pour Chrome et Claude Code |
| **Gemini** en ligne de commande | l'outil `gemini`, déjà connecté |
| **Mistral, Qwen, Llama, DeepSeek…** sur ton Mac | [Ollama](https://ollama.com) et le modèle de ton choix, par exemple `ollama pull ministral-3:14b` |
| **OpenAI, Mistral, OpenRouter, DeepSeek, xAI, Groq, LM Studio…** | une clé, à coller dans les Réglages. Tout service au format OpenAI convient |

Une seule de ces IA suffit pour commencer.

## Premier lancement

L'app n'est pas signée par un compte développeur Apple payant, donc macOS la bloque la première fois :

1. ouvre le `.zip`, glisse **Orboros** dans Applications et ouvre-la ;
2. dans **Réglages Système › Confidentialité et sécurité**, clique sur **Ouvrir quand même**.

Ensuite, Orboros se met à jour toute seule : elle regarde toutes les heures s'il y a une nouvelle version sur GitHub, la télécharge, vérifie sa signature et l'installe quand tu la quittes, ou tout de suite avec **Redémarrer**. macOS peut alors te redemander l'accès à Chrome ou à tes clés.

Si tu utilises Gemini, macOS demande aussi si Orboros peut contrôler Chrome. Ça lui sert à fermer les pages Gemini qu'elle a ouvertes ; celles ouvertes avant la demande restent.

## Ce que tu peux faire

### L'équipe

- **IA déjà installées :** l'app repère Claude Code, Antigravity (`agy`), Codex et tes modèles Ollama, et propose de les ajouter à l'équipe. Antigravity sait aussi créer des images, sans passer par Chrome. Antigravity et Codex n'ont accès ni à tes fichiers personnels ni au reste du Mac.
- **Rôles sur mesure :** décris en une phrase la personne qu'il te faut, l'app écrit son rôle et choisit son IA. Garde-le dans **Mes rôles** pour tes autres équipes.
- **Recrutement :** s'il manque une spécialité, le chef propose une recrue. Tu choisis son IA, puis tu acceptes ou refuses.
- **Modèles locaux :** l'app propose des modèles Ollama adaptés à ton Mac et les installe quand tu cliques, taille annoncée avant.
- **Une seule IA :** écris `@Gemini` ou `@Claude` pour ne parler qu'à elle.
- **Mémoire :** tes goûts et tes règles valent dans tous les salons. Tu peux les relire, les corriger et les effacer.

### Le travail

- **Projet existant :** à la création d'un salon, choisis **Projet existant…**. L'équipe travaille sur une copie du dossier, tu relis chaque différence, puis tu appliques ce que tu gardes. Les anciens fichiers sont sauvegardés et la dernière application s'annule en un clic. Les fichiers cachés, les clés reconnues à leur nom et les paquets installés ne sont pas copiés ; le reste peut être lu par les IA de l'équipe. L'équipe ne peut pas supprimer de fichier. Une suppression n'est jamais cochée d'avance, demande une confirmation et passe par la corbeille.
- **Tes fichiers :** joins-les avec le trombone ou glisse-les dans la conversation (PDF, Word, texte, code, CSV, images ; 20 par message, 50 Mo chacun). Ils sont copiés dans `recus/` et envoyés aux IA de l'équipe, donc aussi aux services en ligne si tu en utilises.
- **Aperçu :** clique sur un fichier produit pour voir la page, le code ou le document dans l'app.
- **Tests :** l'app peut lancer le code produit, avec ton accord, sur une copie isolée : sans internet et sans accès à tes autres fichiers. L'équipe corrige si ça échoue.
- **Session presque pleine :** à 90 % (réglable), une autre IA du salon ou un modèle de ton Mac prend le relais. Sinon l'équipe attend que la session reparte, et te le dit.
- **Reprise :** après une fermeture, un arrêt ou une limite atteinte, **Reprendre** repart de ce qui n'était pas fini. Le Mac ne se met pas en veille tout seul pendant un travail.
- **Petites demandes :** une image ou un texte court se fait sans débat ni bilan. Ça se désactive dans les Réglages.
- **Dictée :** le micro à côté d'**Envoyer** écrit ce que tu dis. Rien ne part avant que tu cliques sur **Envoyer**.
- **Notifications :** quand l'équipe a fini, te répond ou attend ton accord.

### Les images

- **Séries d'images :** « 10 icônes, même style ». L'équipe dessine d'abord un modèle ; une fois validé, il sert de référence aux autres (20 images au maximum), puis une planche les compare.
- **Fond transparent :** demande-le dans ton message, ou clique sur **Fond transparent** sous une image. Le découpage se fait sur ton Mac, sans token, et l'original est gardé. Un trou au milieu de l'objet (une anse, un anneau) garde la couleur du fond. **Vider les trous** rend aussi transparent l'intérieur d'un anneau ou d'une anse.

### Ce que tu contrôles

- **Tu gardes la main :** pause, bouton **Interrompre**, validation des images, nombre d'appels limité par demande.
- **Connexions :** un membre peut consulter GitHub, Google Drive, Notion ou Google Agenda, sans rien pouvoir modifier. GitHub utilise ton compte `gh` ; les autres, les connecteurs de ton compte Claude, donc seulement avec un membre Claude.
- **Envois avec ton accord :** un membre peut proposer une issue, un commentaire ou des fichiers sur GitHub (toujours sur une branche à part, avec une pull request), ou copier des fichiers dans Google Drive (avec l'app Google Drive pour Mac). Tu vois l'envoi exact et rien ne part sans ton clic. À activer dans la fiche du membre.
- **Commandes du chef :** compiler, installer, publier une version… Seul le chef d'équipe peut le proposer. Chaque commande s'affiche en entier, avec ses risques, et attend ton accord (ou **Tout accepter pour la session**, valable dans ce salon jusqu'à la fermeture de l'app) ; elle tourne ensuite pour de vrai, dans ton dossier. À couper dans les Réglages si tu n'en veux pas.
- **Revenir en arrière :** avant chaque commande du chef, Orboros garde une copie du dossier. Tu y reviens depuis la colonne de droite. Ce qui est déjà en ligne ne change pas.
- **Limites en clair :** le dashboard montre le pourcentage utilisé de ta session et de ta semaine, pour Claude et Antigravity, et l'heure où ça repart.
- **Dossier du projet :** l'équipe écrit seulement dans le dossier du projet, ou dans sa copie, et ne lance aucun code hors des tests et des commandes que tu acceptes.
- **Clés :** elles sont dans le trousseau de ton Mac, et ne partent qu'en https.

![Le tableau de bord : un vu-mètre par membre et les tokens par jour](design/capture-dashboard.png)

## À savoir avant de commencer

- **Coût :** les services en ligne facturent chaque appel. Conduire Chrome passe par Claude et consomme beaucoup de tokens (150 000 à 440 000 par échange pendant les essais, surtout du cache).
- **Conditions de Google :** vérifie que cet usage automatisé de Gemini les respecte.
- **Pas encore essayé en vrai :** la 3D dans Roblox Studio, les services en ligne avec une clé, et Gemini en ligne de commande.

## Pour développer

- `scripts/build.sh` construit `dist/Orboros.app` ; `scripts/build.sh public` construit le `.zip` à publier
- `swift test --disable-swift-testing` : tests du moteur avec de fausses IA
- `swift run essai projet|interrompre|equipe-dev|equipe-locale|image|gemini|local "texte" [fichiers…]` : essai réel, hors des vrais salons
- `Orboros --clics <dossier vide>` : presse les vrais boutons sur des données d'essai
- `Orboros --capture <données> <projets> <sortie>` : dessine les écrans en PNG

Le déroulé est dans `Sources/OrborosCore/Moteur.swift`, les équipes dans `Equipes.swift`, les appels aux IA dans `Fournisseurs.swift`.

Données : `~/Library/Application Support/Orboros`. Projets : `~/Orboros`, à changer dans les Réglages.

Les logos des IA appartiennent à leurs propriétaires. Ce projet n'est affilié à aucun d'eux.

## Licence

© 2026 André Albuquerque Joaquim. Code visible, tous droits réservés. L'app est gratuite à utiliser.
