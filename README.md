# Script d'installation Apache Guacamole 1.6.0 pour Debian 13

Script Bash professionnel, sécurisé et idempotent pour l'installation automatisée d'Apache Guacamole 1.6.0 sur Debian 13 (Trixie).

## Caractéristiques principales

### Installation complète
- Apache Guacamole 1.6.0 (serveur + client)
- Tomcat 10 comme serveur d'applications
- MariaDB pour la gestion des utilisateurs et connexions
- Configuration HTTPS avec Let's Encrypt
- Pare-feu UFW configuré
- Fail2ban pour la protection contre les attaques
- Sauvegardes automatiques quotidiennes

### Sécurité avancée
- Port SSH personnalisable avec validation
- Durcissement SSH (désactivation root login, etc.)
- Paramètres sysctl de sécurité réseau
- Mises à jour automatiques de sécurité
- Certificats TLS avec renouvellement automatique
- Fail2ban configuré pour SSH et Guacamole

### Fonctionnalités
- **Idempotent**: peut être réexécuté sans casser l'installation existante
- **Menu interactif** complet avec interface colorée
- **Logging complet** dans `/var/log/guacamole-install.log`
- **Tests de santé** pour vérifier l'état des services
- **Sauvegardes automatiques** avec rétention configurable
- **Gestion des utilisateurs** via interface ou ligne de commande

## Prérequis

- Serveur Debian 13 (Trixie) fraîchement installé
- Accès root (sudo)
- Connexion Internet
- **Pour HTTPS**: Un nom de domaine pointant vers le serveur
- Au minimum 2 Go de RAM recommandés
- 10 Go d'espace disque libre

## Installation rapide

### Méthode 1: Installation interactive (recommandée)

```bash
# Télécharger le script
git clone https://github.com/votre-repo/secure-guacamole-deploy.git
cd secure-guacamole-deploy

# Rendre le script exécutable
chmod +x install_guacamole.sh

# Lancer le menu interactif
sudo ./install_guacamole.sh
```

Ensuite, choisissez l'option **1) Installation complète** dans le menu.

### Méthode 2: Installation automatique

```bash
sudo ./install_guacamole.sh --install
```

## Utilisation du menu interactif

Le script propose un menu complet avec les options suivantes:

```
1) Installation complète          - Installation de tous les composants
2) Mise à jour de Guacamole       - Mise à jour vers une nouvelle version
3) Régénérer le certificat        - Renouveler le certificat Let's Encrypt
4) Créer un utilisateur           - Ajouter un utilisateur Guacamole
5) Informations d'accès           - Afficher les URLs et credentials
6) Tests de santé                 - Vérifier l'état des services
7) Visualiser les logs            - Consulter les journaux système
8) Sauvegarde manuelle            - Lancer une sauvegarde immédiate
9) Désinstaller Guacamole         - Supprimer complètement l'installation
0) Quitter
```

## Options en ligne de commande

```bash
# Installation complète automatique
sudo ./install_guacamole.sh --install

# Désinstallation
sudo ./install_guacamole.sh --uninstall

# Tests de santé
sudo ./install_guacamole.sh --health

# Sauvegarde manuelle
sudo ./install_guacamole.sh --backup

# Aide
./install_guacamole.sh --help
```

## Processus d'installation

L'installation complète effectue les étapes suivantes:

1. **Vérifications préalables**
   - Vérification des privilèges root
   - Validation de la version Debian
   - Test de la connexion Internet

2. **Configuration SSH**
   - Choix du port SSH (22 ou personnalisé)
   - Validation du port (1024-65535)
   - Mise à jour automatique de la configuration

3. **Installation des dépendances**
   - Outils de compilation
   - Bibliothèques Guacamole (Cairo, JPEG, PNG, FreeRDP, etc.)
   - MariaDB
   - Outils de sécurité (UFW, Fail2ban, Certbot)

4. **Compilation de guacamole-server**
   - Téléchargement des sources Apache officielles
   - Compilation avec support FreeRDP
   - Installation dans `/usr/local/sbin/guacd`
   - Création du service systemd

5. **Installation de Tomcat 10**
   - Installation depuis les dépôts Debian
   - Configuration de `GUACAMOLE_HOME`
   - Activation du service

6. **Déploiement de guacamole-client**
   - Téléchargement du WAR officiel
   - Déploiement dans `/var/lib/tomcat10/webapps/`
   - Configuration de la structure `/etc/guacamole/`

7. **Configuration MariaDB**
   - Sécurisation (équivalent mysql_secure_installation)
   - Création de la base `guacamole_db`
   - Import des schémas SQL
   - Génération de credentials sécurisés

8. **Configuration réseau**
   - Pare-feu UFW avec règles SSH/HTTP/HTTPS
   - Application de la nouvelle configuration SSH

9. **Configuration HTTPS (optionnel)**
   - Obtention du certificat Let's Encrypt
   - Création du keystore PKCS12 pour Tomcat
   - Configuration du connecteur HTTPS
   - Renouvellement automatique

10. **Durcissement système**
    - Configuration SSH sécurisée
    - Fail2ban pour SSH et Guacamole
    - Paramètres sysctl de sécurité réseau
    - Mises à jour automatiques

11. **Sauvegardes automatiques**
    - Script de sauvegarde quotidien
    - Timer systemd (2h00 du matin)
    - Rétention configurable (7, 14 ou 30 jours)

12. **Tests et validation**
    - Vérification de tous les services
    - Tests de connectivité
    - Affichage du résumé final

## Accès à Guacamole après installation

### Avec HTTPS (recommandé)
```
URL: https://votre-domaine.com/guacamole
```

### Sans HTTPS
```
URL: http://IP-DU-SERVEUR:8080/guacamole
```

### Credentials par défaut
```
Utilisateur: guacadmin
Mot de passe: guacadmin
```

**⚠️ IMPORTANT**: Changez immédiatement le mot de passe par défaut après la première connexion!

## Configuration post-installation

### 1. Changer le mot de passe administrateur
- Connectez-vous avec `guacadmin/guacadmin`
- Allez dans Settings → Users → guacadmin
- Changez le mot de passe

### 2. Créer des utilisateurs
- Settings → Users → New User
- Définissez les permissions et connexions

### 3. Configurer des connexions
- Settings → Connections → New Connection
- Choisissez le protocole (RDP, VNC, SSH, etc.)
- Configurez les paramètres de connexion

### 4. Tester la connexion SSH sur le nouveau port
Si vous avez changé le port SSH:
```bash
ssh -p NOUVEAU_PORT utilisateur@IP-DU-SERVEUR
```

## Structure des fichiers

```
/etc/guacamole/                          # Configuration Guacamole
├── guacamole.properties                 # Configuration principale
├── extensions/                          # Extensions (JDBC, etc.)
└── lib/                                 # Bibliothèques (MySQL connector)

/var/lib/tomcat10/webapps/               # Applications Tomcat
└── guacamole.war                        # Application Guacamole

/var/log/                                # Logs
├── guacamole-install.log                # Log d'installation
└── tomcat10/                            # Logs Tomcat

/var/backups/guacamole/                  # Sauvegardes
├── sql/                                 # Dumps SQL
└── config/                              # Archives configuration

/root/                                   # Credentials
├── .my.cnf                              # Mot de passe root MariaDB
└── guacamole-db-credentials.txt         # Credentials base Guacamole

/etc/letsencrypt/live/DOMAINE/           # Certificats (si HTTPS)
├── fullchain.pem
├── privkey.pem
├── keystore.p12                         # Keystore Tomcat
└── keystore-password.txt                # Mot de passe keystore
```

## Gestion des sauvegardes

### Sauvegardes automatiques
- **Fréquence**: Quotidienne à 2h00 du matin
- **Contenu**:
  - Dump SQL de la base `guacamole_db`
  - Archive de `/etc/guacamole/`
- **Rétention**: Configurable (7, 14 ou 30 jours)
- **Emplacement**: `/var/backups/guacamole/`

### Restauration d'une sauvegarde SQL
```bash
# Lister les sauvegardes
ls -lh /var/backups/guacamole/sql/

# Restaurer
gunzip < /var/backups/guacamole/sql/guacamole_db-20250116-020000.sql.gz | \
    mysql -u root guacamole_db
```

### Sauvegarde manuelle
```bash
sudo ./install_guacamole.sh --backup
```

## Sécurité

### Ports ouverts (UFW)
- Port SSH (personnalisé ou 22)
- Port 80 (HTTP - redirection et Let's Encrypt)
- Port 443 (HTTPS)

### Fail2ban
- **SSH**: 3 tentatives max, bannissement 1h
- **Guacamole**: 5 tentatives max, bannissement 1h

### Certificats TLS
- Renouvellement automatique via certbot
- Hook de redémarrage Tomcat configuré

### Paramètres SSH sécurisés
- `PermitRootLogin no`
- `MaxAuthTries 3`
- Port personnalisable
- Timeout de session

## Dépannage

### Guacamole n'est pas accessible

1. Vérifier les services:
```bash
sudo systemctl status guacd
sudo systemctl status tomcat10
sudo systemctl status mariadb
```

2. Vérifier les logs:
```bash
# Via le menu
sudo ./install_guacamole.sh
# Choisir option 7

# Ou directement
sudo journalctl -u guacd -n 50
sudo journalctl -u tomcat10 -n 50
tail -f /var/log/guacamole-install.log
```

3. Vérifier le pare-feu:
```bash
sudo ufw status verbose
```

4. Tests de santé:
```bash
sudo ./install_guacamole.sh --health
```

### Erreur de connexion à la base de données

Vérifier les credentials dans:
```bash
cat /etc/guacamole/guacamole.properties
cat /root/guacamole-db-credentials.txt
```

Tester la connexion:
```bash
mysql -u guacamole_user -p guacamole_db
```

### Problème de certificat SSL

Régénérer le certificat:
```bash
sudo ./install_guacamole.sh
# Choisir option 3
```

Ou manuellement:
```bash
sudo certbot renew --force-renewal
```

### Port SSH personnalisé ne fonctionne pas

1. Vérifier la configuration:
```bash
grep "^Port" /etc/ssh/sshd_config
```

2. Vérifier UFW:
```bash
sudo ufw status | grep VOTRE_PORT
```

3. Tester SSH:
```bash
sudo sshd -t
```

## Mise à jour de Guacamole

La mise à jour vers une version ultérieure n'est pas encore automatisée dans ce script. Pour mettre à jour manuellement:

1. Sauvegardez votre configuration actuelle
2. Téléchargez la nouvelle version
3. Compilez le nouveau guacamole-server
4. Remplacez le guacamole.war
5. Redémarrez les services

Consultez la documentation officielle: https://guacamole.apache.org/doc/gug/

## Désinstallation

Pour supprimer complètement Guacamole:

```bash
sudo ./install_guacamole.sh --uninstall
```

Cela supprimera:
- Les services guacd et Tomcat
- Les fichiers de configuration
- Optionnellement la base de données

Les sauvegardes dans `/var/backups/guacamole/` seront conservées.

## Support et documentation

- **Documentation officielle Guacamole**: https://guacamole.apache.org/doc/gug/
- **Logs d'installation**: `/var/log/guacamole-install.log`
- **Apache Guacamole**: https://guacamole.apache.org/

## Licence

Ce script est fourni tel quel, sans garantie. Utilisez-le à vos propres risques.

## Améliorations futures

- Automatisation de la mise à jour vers de nouvelles versions
- Support de PostgreSQL en alternative à MariaDB
- Intégration LDAP/Active Directory
- Configuration multi-tenant
- Monitoring avec Prometheus/Grafana
- Support de la haute disponibilité

## Auteur

Script créé par un expert Linux/DevOps/Sécurité pour l'installation automatisée et sécurisée d'Apache Guacamole.
