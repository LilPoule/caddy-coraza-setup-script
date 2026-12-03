<div align="center">
  <h1>🛡️ Script Automatisé Node.js + Caddy + Coraza WAF</h1>
  <p>
    <strong>Script Bash tout-en-un pour déployer une web-app Node.js derrière un Reverse Proxy HTTPS et un WAF</strong>
  </p>
  <p>
    <img src="https://img.shields.io/badge/NODE.JS-339933?style=for-the-badge&logo=nodedotjs&logoColor=white" alt="Node.js" />
    <img src="https://img.shields.io/badge/Reverse%20Proxy-Caddy-1F88C0?style=for-the-badge&logo=caddy&logoColor=white" alt="Caddy" />
    <img src="https://img.shields.io/badge/WAF-Coraza%20%2B%20OWASP%20CRS-DC2626?style=for-the-badge&logo=securityscorecard&logoColor=white" alt="Coraza WAF" />
  </p>
</div>

---

Ce repo contient un script Bash (`caddy-coraza.sh`) conçu pour automatiser le déploiement complet et sécurisé d'une application **Node.js** sur un serveur Linux (Debian).

Il met en place une architecture de production moderne combinant **Caddy** (serveur web / reverse proxy avec HTTPS automatique) et **Coraza WAF** (pare-feu applicatif web) couplé aux règles de sécurité **OWASP CRS**.

## 📚 Concepts Clés : Reverse Proxy & WAF

Avant d'utiliser le script, voici comment fonctionne l'architecture mise en place et pourquoi elle est essentielle pour sécuriser une application web.

### 1. Qu'est-ce qu'un Reverse Proxy ? (Exemple : Caddy)

Un **Reverse Proxy** est un serveur placé en première ligne entre les visiteurs et votre application backend (ici, votre serveur Node.js). Les utilisateurs ne communiquent jamais directement avec votre code Node.js ; ils passent obligatoirement par le reverse proxy.

**Pourquoi utiliser Caddy comme Reverse Proxy ?**

* **Isolation et Sécurité :** Votre application Node.js tourne uniquement en local (`127.0.0.1:3000`). Elle n'est pas exposée directement sur Internet.
* **HTTPS Automatique :** Caddy gère nativement la génération et le renouvellement des certificats SSL/TLS (via Let's Encrypt) sans aucune configuration complexe.
* **Performance :** Il prend en charge la compression moderne des données (`zstd` et `gzip`) et le protocole HTTP/3 avant de transmettre les requêtes à Node.js.
* **En-têtes de sécurité :** Il ajoute automatiquement des protections HTTP (HSTS, anti-clickjacking `X-Frame-Options`, masquage de la signature du serveur).

```text
[ Visiteur (HTTPS) ] ──▶ [ Caddy (Reverse Proxy :443) ] ──▶ [ App Node.js (Local 127.0.0.1:3000) ]
```

### 2. Qu'est-ce qu'un WAF ? (Exemple : Coraza WAF)

Un **WAF** (*Web Application Firewall* ) agit comme un garde du corps spécialisé dans le trafic HTTP/HTTPS. Contrairement à un pare-feu réseau classique qui se contente d'ouvrir ou fermer des ports (ex: port 80 ou 443), le WAF **inspecte le contenu même des requêtes web** (URL, en-têtes, cookies, corps JSON/formulaires).

**Pourquoi utiliser Coraza WAF avec les règles OWASP CRS ?**

* **Protection contre les attaques web :** Coraza détecte et bloque les tentatives d'injections SQL, les failles XSS, les inclusions de fichiers locaux (LFI), ou encore les bots malveillants.
* **Intégration native dans Caddy :** Coraza est compilé directement au cœur de Caddy. Chaque requête entrante est analysée *avant* même d'atteindre votre application Node.js.
* **Deux modes de fonctionnement :**
  * `DetectionOnly` **(Observation)** : Analyse le trafic et enregistre les alertes dans un fichier de log sans bloquer les utilisateurs.
  * `On` **(Blocage strict)** : Rejette immédiatement toute requête suspecte avec une erreur `403 Forbidden`.

```text
[ Requête Malveillante ] ──▶ [ Caddy + Coraza WAF ] ──❌ Bloquée (403 Forbidden)
[ Requête Légitime     ] ──▶ [ Caddy + Coraza WAF ] ──✅ Transmise à Node.js
```

## ⚙️ Ce que fait le script

Le script `setup-caddy-coraza.sh` automatise le déploiement complet en deux temps : **3 questions rapides** au lancement, suivies de **6 étapes d'installation**.

### 1. Configuration interactive (avec valeurs par défaut)

Si vous appuyez simplement sur `Entrée`, le script configure automatiquement un environnement de test local prêt à l'emploi :

| Paramètre demandé | Valeur par défaut | Usage |
| :--- | :--- | :--- |
| **Adresse / Domaine** | `http://localhost` | `http://localhost` en local/VM, ou `votre-domaine.fr` en production (active HTTPS + HSTS automatiquement). |
| **Port de l'application** | `3000` | Port local de votre serveur backend (`127.0.0.1:<port>`). |
| **Mode du WAF** | `On` | `On` pour bloquer les attaques (`403 Forbidden`), `DetectionOnly` pour uniquement les journaliser. |

### 2. Exécution automatisée (6 étapes)

1. **Outillage système :** Installe `curl`, `git`, `Go` et `xcaddy` uniquement s'ils sont absents.
2. **Compilation sur mesure :** Compile Caddy avec le module officiel `coraza-caddy/v2` dans `/usr/bin/caddy`.
3. **Isolation & Permissions :** Crée l'utilisateur système `caddy`, prépare `/var/log/caddy/coraza_audit.log` et applique les droits stricts (`chown`/`chmod`) pour éviter tout blocage au démarrage.
4. **Règles de sécurité :** Télécharge `coraza.conf-recommended`, applique le mode WAF choisi et clone le dépôt officiel **OWASP Core Rule Set (CRS)** dans `/etc/caddy/coreruleset`.
5. **Génération & Validation du `Caddyfile` :** Écrit une configuration propre (directives `Include` à jour, compression `zstd`/`gzip`, en-têtes de sécurité, HSTS conditionnel), formate le fichier et le valide **en tant qu'utilisateur `caddy`**.
6. **Service Systemd :** Crée `/etc/systemd/system/caddy.service`, active le lancement automatique au démarrage (`enable`) et démarre Caddy immédiatement.

## 🚀 Prérequis & Utilisation

### Prérequis

* **OS :** Debian ou Ubuntu (architecture `amd64`).
* **Droits :** Accès `root` ou `sudo`.
* **Application locale :** Un serveur web déjà actif sur la machine (ex : Node.js sur `127.0.0.1:3000`).
* **Production uniquement :** Un nom de domaine pointant vers l'IP publique du serveur (enregistrement DNS `A`/`AAAA`) et les ports `80` et `443` ouverts.

### Installation

1. **Rendez le script exécutable :**
   ```bash
   chmod +x setup-caddy-coraza.sh
   ```

2. **Lancez l'installation avec `sudo` :**
   ```bash
   sudo ./setup-caddy-coraza.sh
   ```

3. **Vérifiez que Caddy et Coraza filtrent bien le trafic** *(interrogez le port `80` sans `:3000`, sinon vous contournez Caddy)* :
   ```bash
   # Requête normale → doit renvoyer HTTP/1.1 200 OK (avec l'en-tête Via: 1.1 Caddy)
   curl -I http://localhost

   # Simulation d'attaque XSS → doit renvoyer HTTP/1.1 403 Forbidden
   curl -I "http://localhost/?test=<script>alert(1)</script>"
   ```

## 🛠️ Commandes utiles après le déploiement

* **Suivre les blocages et alertes du WAF en temps réel :**
  ```bash
  sudo tail -f /var/log/caddy/coraza_audit.log
  ```

* **Passer le WAF en mode Observation (`DetectionOnly`) ou Blocage (`On`) :**
  ```bash
  # Mode Observation (journalise sans bloquer)
  sudo sed -i 's/^SecRuleEngine On/SecRuleEngine DetectionOnly/' /etc/caddy/coraza.conf
  sudo systemctl reload caddy

  # Mode Blocage strict (rejette avec 403 Forbidden)
  sudo sed -i 's/^SecRuleEngine DetectionOnly/SecRuleEngine On/' /etc/caddy/coraza.conf
  sudo systemctl reload caddy
  ```

* **Valider une modification manuelle du `Caddyfile` avant de recharger :**
  ```bash
  sudo su -s /bin/sh caddy -c "/usr/bin/caddy validate --config /etc/caddy/Caddyfile"
  sudo systemctl reload caddy
  ```

* **Vérifier l'état du service Caddy ou lire les logs d'erreur :**
  ```bash
  sudo systemctl status caddy
  journalctl -u caddy -n 30 --no-pager
  ```

---
<div align="center">

Conçu par **LiL PouLaY**

*Formats supportés : Node.js • Bash*

Script mis à jour le 03/12/2026

[![Github: LiLPouLe](https://img.shields.io/badge/Github-LiLPouLe-10b981?style=social&logo=github&logoColor=000000)](https://github.com/LiLPouLe)

</div>
