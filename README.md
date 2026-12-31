<p align="center"><img src="design/logo.png" width="128" alt="Logo d'Équipe : quatre curseurs de console"></p>

# Équipe

Une app Mac où quatre IA travaillent ensemble comme des collègues. Tu envoies un message dans un salon, elles en discutent, se partagent les tâches et te livrent le résultat.

![Le salon : la conversation à gauche, une tranche de console par IA à droite](design/capture-salon.png)

| IA | Rôle |
|---|---|
| **Claude** | chef d'équipe : plan, code, décisions, bilan |
| **Directeur artistique** (un petit modèle Claude) | écrit les prompts d'images et contrôle le résultat |
| **Gemini** | avis, relecture, images avec Nano Banana, dans ton Chrome |
| **Mistral** | résumés et premiers jets, en local avec Ollama |

- **Un salon par projet**, avec un dossier où l'équipe range son travail.
- **Tu gardes la main** : pause, arrêt, validation des images, nombre d'appels limité par demande.
- **Un tableau de bord** : tokens par IA, par jour et par salon, coût estimé, images, échecs.
- **Prudente** : Claude écrit seulement dans le dossier du projet et n'exécute aucun code.

Projet en cours : le passage en 3D dans Roblox Studio n'a pas encore été essayé en vrai.

## Installer

Il faut macOS 14 ou plus, les outils Swift d'Xcode et :

1. [Claude Code](https://claude.com/claude-code), connecté à ton compte ;
2. Google Chrome avec l'extension Claude, connecté à [Gemini](https://gemini.google.com) ;
3. [Ollama](https://ollama.com), puis le modèle de l'équipe (9 Go) :

```bash
ollama pull ministral-3:14b
ollama create mistral-equipe -f Modelfile
```

Ensuite :

```bash
scripts/build.sh
open dist/Équipe.app
```

À la première demande faite à Gemini, macOS demande si Équipe peut contrôler Chrome. Ça lui sert à fermer les pages Gemini qu'elle a ouvertes ; les onglets déjà ouverts avant la demande restent.

**À savoir** : piloter Chrome passe par Claude et consomme beaucoup de tokens (150 000 à 320 000 par échange pendant les essais, surtout du cache). Vérifie aussi que cet usage automatisé respecte les conditions de Google.

![Le tableau de bord : un vu-mètre par IA et les tokens par jour](design/capture-dashboard.png)

## Pour développer

- `swift test --disable-swift-testing` : tests du moteur avec de fausses IA
- `swift run essai image|gemini|mistral|projet "texte"` : essai réel, hors des vrais salons
- `Equipe --capture <données> <projets> <sortie>` : dessine les écrans en PNG

Le déroulé est dans `Sources/EquipeCore/Moteur.swift` : tri, avis de Gemini, plan, tâches en parallèle (une par IA), relecture croisée avec une correction au plus, bilan. Les appels aux IA sont dans `Fournisseurs.swift`.

Données : `~/Library/Application Support/Equipe`. Projets : `~/Perso/Code/Equipe-projets`.

Les logos de Claude, Gemini et Mistral appartiennent à leurs propriétaires. Ce projet n'est affilié à aucun d'eux.
