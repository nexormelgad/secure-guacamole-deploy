#!/bin/bash
################################################################################
# Script d'installation Apache Guacamole 1.6.0 sur Debian 13 (Trixie)
# Auteur: Expert Linux/DevOps/Sécurité
# Version: 1.0
# Description: Installation automatisée, sécurisée et idempotente de Guacamole
#              avec Tomcat 10, MariaDB, Let's Encrypt, UFW, Fail2ban
################################################################################

set -euo pipefail

################################################################################
# VARIABLES GLOBALES
################################################################################

readonly SCRIPT_VERSION="1.0"
readonly GUACAMOLE_VERSION="1.6.0"
readonly LOG_FILE="/var/log/guacamole-install.log"
readonly GUACAMOLE_HOME="/etc/guacamole"
readonly TOMCAT_WEBAPPS="/var/lib/tomcat10/webapps"
readonly GUACAMOLE_SRC="/usr/local/src"
readonly DB_NAME="guacamole_db"
readonly DB_USER="guacamole_user"
readonly DB_CREDENTIALS_FILE="/root/guacamole-db-credentials.txt"
readonly BACKUP_DIR="/var/backups/guacamole"
readonly GUACD_USER="guacsys"

# Variables configurables
SSH_PORT=22
DOMAIN_NAME=""
CERTBOT_EMAIL=""
DB_PASSWORD=""
BACKUP_RETENTION_DAYS=7

# Couleurs pour l'affichage
readonly RED='\033[0;31m'
readonly GREEN='\033[0;32m'
readonly YELLOW='\033[1;33m'
readonly BLUE='\033[0;34m'
readonly MAGENTA='\033[0;35m'
readonly CYAN='\033[0;36m'
readonly WHITE='\033[1;37m'
readonly NC='\033[0m' # No Color

################################################################################
# FONCTIONS UTILITAIRES
################################################################################

# Fonction de logging
log() {
    local level="$1"
    shift
    local message="$*"
    local timestamp
    timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo "[${timestamp}] [${level}] ${message}" | tee -a "${LOG_FILE}"
}

log_info() {
    log "INFO" "$@"
    echo -e "${CYAN}[INFO]${NC} $*"
}

log_success() {
    log "SUCCESS" "$@"
    echo -e "${GREEN}[✔]${NC} $*"
}

log_warning() {
    log "WARNING" "$@"
    echo -e "${YELLOW}[WARNING]${NC} $*"
}

log_error() {
    log "ERROR" "$@"
    echo -e "${RED}[ERROR]${NC} $*" >&2
}

log_section() {
    local message="$*"
    log "SECTION" "$message"
    echo ""
    echo -e "${MAGENTA}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo -e "${WHITE}$message${NC}"
    echo -e "${MAGENTA}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo ""
}

# Fonction pour afficher un message d'erreur et quitter
die() {
    log_error "$@"
    exit 1
}

# Trap pour nettoyer en cas d'interruption
cleanup() {
    local exit_code=$?
    if [ $exit_code -ne 0 ]; then
        log_error "Le script s'est terminé avec une erreur (code: $exit_code)"
        log_error "Consultez le fichier de log: ${LOG_FILE}"
    fi
}

trap cleanup EXIT INT TERM

# Fonction pour demander une confirmation
confirm() {
    local prompt="$1"
    local response
    read -r -p "${prompt} (o/n): " response
    case "$response" in
        [oO]|[oO][uU][iI])
            return 0
            ;;
        *)
            return 1
            ;;
    esac
}

# Fonction pour générer un mot de passe sécurisé
generate_password() {
    local length="${1:-32}"
    tr -dc 'A-Za-z0-9!@#$%^&*()_+-=' < /dev/urandom | head -c "${length}"
}

# Fonction pour vérifier si un package est installé
is_package_installed() {
    dpkg -l "$1" 2>/dev/null | grep -q '^ii'
}

# Fonction pour vérifier si un service est actif
is_service_active() {
    systemctl is-active --quiet "$1"
}

# Fonction pour vérifier si un service existe
service_exists() {
    systemctl list-unit-files | grep -q "^$1"
}

################################################################################
# VÉRIFICATIONS PRÉALABLES
################################################################################

check_root() {
    log_section "Vérification des privilèges root"
    if [ "$(id -u)" -ne 0 ]; then
        die "Ce script doit être exécuté en tant que root. Utilisez: sudo $0"
    fi
    log_success "Exécution en tant que root confirmée"
}

check_debian_version() {
    log_section "Vérification de la version Debian"

    if [ ! -f /etc/os-release ]; then
        die "Fichier /etc/os-release introuvable"
    fi

    source /etc/os-release

    if [ "$ID" != "debian" ]; then
        die "Ce script est conçu pour Debian. Système détecté: $ID"
    fi

    # Debian 13 = Trixie
    if [ "$VERSION_ID" != "13" ] && [ "$VERSION_CODENAME" != "trixie" ]; then
        log_warning "Ce script est optimisé pour Debian 13 (Trixie)"
        log_warning "Version détectée: $VERSION_ID ($VERSION_CODENAME)"
        if ! confirm "Voulez-vous continuer malgré tout?"; then
            exit 0
        fi
    else
        log_success "Debian 13 (Trixie) détecté"
    fi
}

check_internet_connection() {
    log_section "Vérification de la connexion Internet"

    if ! ping -c 1 -W 3 8.8.8.8 >/dev/null 2>&1; then
        die "Pas de connexion Internet détectée"
    fi

    log_success "Connexion Internet OK"
}

initialize_log() {
    mkdir -p "$(dirname "${LOG_FILE}")"
    touch "${LOG_FILE}"
    chmod 640 "${LOG_FILE}"
    log_info "=== Démarrage de l'installation Guacamole ${GUACAMOLE_VERSION} ==="
    log_info "Date: $(date)"
    log_info "Utilisateur: $(whoami)"
    log_info "Hostname: $(hostname)"
}

################################################################################
# CONFIGURATION DU PORT SSH
################################################################################

configure_ssh_port() {
    log_section "Configuration du port SSH"

    local current_port
    current_port=$(grep -E "^#?Port " /etc/ssh/sshd_config | awk '{print $2}' | head -1)
    current_port=${current_port:-22}

    echo -e "${CYAN}Port SSH actuel: ${current_port}${NC}"
    echo ""
    echo "1) Conserver le port SSH actuel (${current_port})"
    echo "2) Définir un port SSH personnalisé"
    echo ""

    local choice
    read -r -p "Votre choix [1-2]: " choice

    case "$choice" in
        1)
            SSH_PORT=$current_port
            log_info "Port SSH conservé: ${SSH_PORT}"
            ;;
        2)
            while true; do
                read -r -p "Entrez le nouveau port SSH (1024-65535): " SSH_PORT
                if [[ "$SSH_PORT" =~ ^[0-9]+$ ]] && [ "$SSH_PORT" -ge 1024 ] && [ "$SSH_PORT" -le 65535 ]; then
                    break
                else
                    log_error "Port invalide. Veuillez entrer un nombre entre 1024 et 65535"
                fi
            done
            log_info "Nouveau port SSH: ${SSH_PORT}"

            # Mise à jour de /etc/ssh/sshd_config
            log_info "Mise à jour de /etc/ssh/sshd_config"

            if grep -q "^Port " /etc/ssh/sshd_config; then
                sed -i "s/^Port .*/Port ${SSH_PORT}/" /etc/ssh/sshd_config
            elif grep -q "^#Port " /etc/ssh/sshd_config; then
                sed -i "s/^#Port .*/Port ${SSH_PORT}/" /etc/ssh/sshd_config
            else
                echo "Port ${SSH_PORT}" >> /etc/ssh/sshd_config
            fi

            # Test de la configuration
            log_info "Test de la configuration SSH"
            if ! sshd -t; then
                die "Erreur dans la configuration SSH"
            fi

            log_success "Configuration SSH valide"
            ;;
        *)
            log_error "Choix invalide"
            configure_ssh_port
            return
            ;;
    esac
}

apply_ssh_configuration() {
    log_section "Application de la configuration SSH"

    if [ "$SSH_PORT" -ne 22 ]; then
        log_warning "Le port SSH sera changé vers: ${SSH_PORT}"
        log_warning "Assurez-vous d'avoir une autre session SSH ouverte avant de continuer!"

        if ! confirm "Confirmer le changement de port SSH?"; then
            log_info "Changement de port SSH annulé"
            SSH_PORT=22
            return
        fi

        # Recharger SSH sans couper la connexion
        log_info "Rechargement de SSH..."
        systemctl reload sshd

        log_success "SSH rechargé avec le port ${SSH_PORT}"
        log_warning "Testez la connexion SSH sur le port ${SSH_PORT} AVANT de fermer cette session!"
    fi
}

################################################################################
# INSTALLATION DES DÉPENDANCES
################################################################################

update_system() {
    log_section "Mise à jour du système"

    log_info "Mise à jour de la liste des paquets..."
    apt-get update -qq || die "Échec de la mise à jour des paquets"

    log_info "Mise à niveau des paquets installés..."
    DEBIAN_FRONTEND=noninteractive apt-get upgrade -y -qq

    log_success "Système mis à jour"
}

install_build_dependencies() {
    log_section "Installation des dépendances de compilation"

    local packages=(
        build-essential
        autoconf
        automake
        libtool-bin
        pkg-config
        git
    )

    log_info "Installation: ${packages[*]}"
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "${packages[@]}" || die "Échec de l'installation des dépendances de build"

    log_success "Dépendances de compilation installées"
}

install_guacamole_dependencies() {
    log_section "Installation des dépendances Guacamole"

    local packages=(
        libcairo2-dev
        libjpeg62-turbo-dev
        libpng-dev
        libwebp-dev
        libossp-uuid-dev
        libavcodec-dev
        libavformat-dev
        libavutil-dev
        libswscale-dev
        libpango1.0-dev
        libssh2-1-dev
        libtelnet-dev
        libvncserver-dev
        libpulse-dev
        libssl-dev
        libvorbis-dev
        libwebsockets-dev
        freerdp2-dev
        libfreerdp-client2-2
    )

    log_info "Installation: ${packages[*]}"
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "${packages[@]}" || die "Échec de l'installation des dépendances Guacamole"

    log_success "Dépendances Guacamole installées"
}

install_system_tools() {
    log_section "Installation des outils système"

    local packages=(
        curl
        wget
        unzip
        gnupg
        lsb-release
        ca-certificates
        apt-transport-https
        software-properties-common
    )

    log_info "Installation: ${packages[*]}"
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "${packages[@]}" || die "Échec de l'installation des outils système"

    log_success "Outils système installés"
}

install_mariadb() {
    log_section "Installation de MariaDB"

    if is_package_installed mariadb-server; then
        log_warning "MariaDB déjà installé"
        return 0
    fi

    log_info "Installation de MariaDB..."
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq mariadb-server mariadb-client || die "Échec de l'installation de MariaDB"

    # Démarrer MariaDB
    systemctl enable mariadb
    systemctl start mariadb

    log_success "MariaDB installé et démarré"
}

install_security_tools() {
    log_section "Installation des outils de sécurité"

    local packages=(
        ufw
        fail2ban
        certbot
        unattended-upgrades
        apt-listchanges
    )

    log_info "Installation: ${packages[*]}"
    DEBIAN_FRONTEND=noninteractive apt-get install -y -qq "${packages[@]}" || die "Échec de l'installation des outils de sécurité"

    log_success "Outils de sécurité installés"
}

install_all_dependencies() {
    update_system
    install_system_tools
    install_build_dependencies
    install_guacamole_dependencies
    install_mariadb
    install_security_tools
}

################################################################################
# COMPILATION ET INSTALLATION DE GUACAMOLE-SERVER
################################################################################

compile_guacamole_server() {
    log_section "Compilation de guacamole-server ${GUACAMOLE_VERSION}"

    local src_dir="${GUACAMOLE_SRC}/guacamole-server-${GUACAMOLE_VERSION}"

    # Vérifier si déjà compilé
    if [ -f /usr/local/sbin/guacd ]; then
        log_warning "guacd déjà présent dans /usr/local/sbin"
        if ! confirm "Recompiler guacamole-server?"; then
            log_info "Compilation ignorée"
            return 0
        fi
    fi

    mkdir -p "${GUACAMOLE_SRC}"
    cd "${GUACAMOLE_SRC}"

    # Télécharger les sources
    local tarball="guacamole-server-${GUACAMOLE_VERSION}.tar.gz"
    local url="https://downloads.apache.org/guacamole/${GUACAMOLE_VERSION}/source/${tarball}"

    log_info "Téléchargement depuis: ${url}"

    if [ ! -f "${tarball}" ]; then
        wget -q --show-progress "${url}" || die "Échec du téléchargement de guacamole-server"
    else
        log_info "Archive déjà téléchargée"
    fi

    # Décompresser
    log_info "Décompression..."
    if [ -d "${src_dir}" ]; then
        rm -rf "${src_dir}"
    fi
    tar -xzf "${tarball}" || die "Échec de la décompression"

    cd "${src_dir}"

    # Configuration
    log_info "Configuration (./configure)..."
    ./configure --with-init-dir=/etc/init.d --enable-allow-freerdp-snapshots 2>&1 | tee -a "${LOG_FILE}"

    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        die "Échec de la configuration de guacamole-server"
    fi

    # Compilation
    log_info "Compilation (make)... Cela peut prendre plusieurs minutes"
    make -j$(nproc) 2>&1 | tee -a "${LOG_FILE}"

    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        die "Échec de la compilation de guacamole-server"
    fi

    # Installation
    log_info "Installation (make install)..."
    make install 2>&1 | tee -a "${LOG_FILE}"

    if [ ${PIPESTATUS[0]} -ne 0 ]; then
        die "Échec de l'installation de guacamole-server"
    fi

    # Mise à jour du cache des bibliothèques
    log_info "Mise à jour du cache des bibliothèques (ldconfig)..."
    ldconfig

    log_success "guacamole-server ${GUACAMOLE_VERSION} compilé et installé"
}

create_guacd_user() {
    log_section "Création de l'utilisateur système ${GUACD_USER}"

    if id "${GUACD_USER}" >/dev/null 2>&1; then
        log_warning "L'utilisateur ${GUACD_USER} existe déjà"
    else
        useradd -r -s /usr/sbin/nologin -d /var/lib/guacd "${GUACD_USER}"
        log_success "Utilisateur ${GUACD_USER} créé"
    fi
}

create_guacd_service() {
    log_section "Création du service systemd guacd"

    local service_file="/etc/systemd/system/guacd.service"

    cat > "${service_file}" <<'EOF'
[Unit]
Description=Guacamole Server
Documentation=man:guacd(8)
After=network.target

[Service]
Type=simple
User=guacsys
ExecStart=/usr/local/sbin/guacd -f
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

    log_info "Service guacd créé: ${service_file}"

    # Recharger systemd
    systemctl daemon-reload

    # Activer et démarrer guacd
    systemctl enable guacd
    systemctl restart guacd

    # Vérifier le statut
    if is_service_active guacd; then
        log_success "Service guacd démarré et actif"
    else
        die "Le service guacd n'a pas pu démarrer. Vérifiez: journalctl -u guacd"
    fi
}

################################################################################
# INSTALLATION DE TOMCAT 10
################################################################################

install_tomcat() {
    log_section "Installation de Tomcat 10"

    if is_package_installed tomcat10; then
        log_warning "Tomcat 10 déjà installé"
    else
        log_info "Installation de Tomcat 10..."
        DEBIAN_FRONTEND=noninteractive apt-get install -y -qq tomcat10 tomcat10-admin tomcat10-common tomcat10-user || die "Échec de l'installation de Tomcat 10"
        log_success "Tomcat 10 installé"
    fi

    # Vérifier le dossier webapps
    if [ ! -d "${TOMCAT_WEBAPPS}" ]; then
        mkdir -p "${TOMCAT_WEBAPPS}"
        chown -R tomcat:tomcat "${TOMCAT_WEBAPPS}"
    fi

    # Activer et démarrer Tomcat
    systemctl enable tomcat10
    systemctl start tomcat10

    # Vérifier le statut
    if is_service_active tomcat10; then
        log_success "Tomcat 10 actif"
    else
        log_warning "Tomcat 10 ne semble pas actif. Vérifiez: journalctl -u tomcat10"
    fi
}

configure_tomcat_guacamole_home() {
    log_section "Configuration de GUACAMOLE_HOME pour Tomcat"

    local tomcat_service_dir="/etc/systemd/system/tomcat10.service.d"
    local override_file="${tomcat_service_dir}/guacamole.conf"

    mkdir -p "${tomcat_service_dir}"

    cat > "${override_file}" <<EOF
[Service]
Environment="GUACAMOLE_HOME=${GUACAMOLE_HOME}"
EOF

    log_info "Override systemd créé: ${override_file}"

    systemctl daemon-reload

    log_success "GUACAMOLE_HOME configuré pour Tomcat"
}

################################################################################
# INSTALLATION DE GUACAMOLE-CLIENT
################################################################################

install_guacamole_client() {
    log_section "Installation de guacamole-client ${GUACAMOLE_VERSION}"

    local war_file="guacamole-${GUACAMOLE_VERSION}.war"
    local url="https://downloads.apache.org/guacamole/${GUACAMOLE_VERSION}/binary/${war_file}"
    local dest="${TOMCAT_WEBAPPS}/guacamole.war"

    log_info "Téléchargement depuis: ${url}"

    cd /tmp
    wget -q --show-progress "${url}" || die "Échec du téléchargement de guacamole.war"

    # Déployer
    log_info "Déploiement dans: ${dest}"
    cp "${war_file}" "${dest}"
    chown tomcat:tomcat "${dest}"

    rm -f "${war_file}"

    log_success "guacamole-client installé"
}

create_guacamole_structure() {
    log_section "Création de la structure ${GUACAMOLE_HOME}"

    mkdir -p "${GUACAMOLE_HOME}"/{extensions,lib}

    log_success "Structure ${GUACAMOLE_HOME} créée"
}

################################################################################
# CONFIGURATION DE MARIADB
################################################################################

secure_mariadb() {
    log_section "Sécurisation de MariaDB"

    log_info "Exécution de mysql_secure_installation automatisé..."

    # Générer un mot de passe root MySQL
    local mysql_root_password
    mysql_root_password=$(generate_password 32)

    # Sécurisation
    mysql -u root <<-EOF
		UPDATE mysql.user SET Password=PASSWORD('${mysql_root_password}') WHERE User='root';
		DELETE FROM mysql.user WHERE User='';
		DELETE FROM mysql.user WHERE User='root' AND Host NOT IN ('localhost', '127.0.0.1', '::1');
		DROP DATABASE IF EXISTS test;
		DELETE FROM mysql.db WHERE Db='test' OR Db='test\\_%';
		FLUSH PRIVILEGES;
	EOF

    # Sauvegarder le mot de passe root
    echo "# Mot de passe root MariaDB" > /root/.my.cnf
    echo "[client]" >> /root/.my.cnf
    echo "user=root" >> /root/.my.cnf
    echo "password=${mysql_root_password}" >> /root/.my.cnf
    chmod 600 /root/.my.cnf

    log_success "MariaDB sécurisé (credentials dans /root/.my.cnf)"
}

create_guacamole_database() {
    log_section "Création de la base de données Guacamole"

    # Générer un mot de passe pour l'utilisateur guacamole
    DB_PASSWORD=$(generate_password 32)

    # Créer la base et l'utilisateur
    log_info "Création de la base ${DB_NAME} et de l'utilisateur ${DB_USER}..."

    mysql -u root <<-EOF
		CREATE DATABASE IF NOT EXISTS ${DB_NAME};
		CREATE USER IF NOT EXISTS '${DB_USER}'@'localhost' IDENTIFIED BY '${DB_PASSWORD}';
		GRANT SELECT,INSERT,UPDATE,DELETE ON ${DB_NAME}.* TO '${DB_USER}'@'localhost';
		FLUSH PRIVILEGES;
	EOF

    log_success "Base de données ${DB_NAME} créée"

    # Télécharger et importer les scripts SQL
    log_info "Téléchargement des scripts SQL JDBC..."

    local jdbc_version="${GUACAMOLE_VERSION}"
    local jdbc_tarball="guacamole-auth-jdbc-${jdbc_version}.tar.gz"
    local jdbc_url="https://downloads.apache.org/guacamole/${jdbc_version}/binary/${jdbc_tarball}"

    cd /tmp
    wget -q --show-progress "${jdbc_url}" || die "Échec du téléchargement des scripts JDBC"

    tar -xzf "${jdbc_tarball}"

    # Importer le schéma
    local sql_script="guacamole-auth-jdbc-${jdbc_version}/mysql/schema/*.sql"

    log_info "Import des scripts SQL..."

    for script in guacamole-auth-jdbc-${jdbc_version}/mysql/schema/*.sql; do
        if [ -f "$script" ]; then
            log_info "Import de: $(basename "$script")"
            mysql -u root "${DB_NAME}" < "$script"
        fi
    done

    # Copier le JAR MySQL dans Guacamole
    log_info "Installation du connecteur MySQL JDBC..."
    cp guacamole-auth-jdbc-${jdbc_version}/mysql/guacamole-auth-jdbc-mysql-${jdbc_version}.jar "${GUACAMOLE_HOME}/extensions/"

    # Télécharger le driver MySQL Connector/J
    log_info "Téléchargement du driver MySQL Connector/J..."
    local connector_url="https://dev.mysql.com/get/Downloads/Connector-J/mysql-connector-j_9.1.0-1debian13_all.deb"
    wget -q --show-progress "${connector_url}" -O mysql-connector.deb || {
        log_warning "Échec du téléchargement du connecteur officiel, utilisation d'une alternative"
        # Alternative: installer depuis les dépôts
        DEBIAN_FRONTEND=noninteractive apt-get install -y -qq libmariadb-java
        ln -sf /usr/share/java/mariadb-java-client.jar "${GUACAMOLE_HOME}/lib/mariadb-java-client.jar"
    }

    if [ -f mysql-connector.deb ]; then
        dpkg -i mysql-connector.deb || true
        # Trouver et copier le JAR
        find /usr/share -name "mysql-connector-*.jar" -exec cp {} "${GUACAMOLE_HOME}/lib/" \;
        rm -f mysql-connector.deb
    fi

    # Nettoyer
    rm -rf "guacamole-auth-jdbc-${jdbc_version}" "${jdbc_tarball}"

    # Sauvegarder les credentials
    cat > "${DB_CREDENTIALS_FILE}" <<EOF
# Credentials de la base de données Guacamole
# Généré le: $(date)

DATABASE: ${DB_NAME}
USER: ${DB_USER}
PASSWORD: ${DB_PASSWORD}
HOST: localhost
PORT: 3306
EOF

    chmod 600 "${DB_CREDENTIALS_FILE}"

    log_success "Base de données configurée (credentials dans ${DB_CREDENTIALS_FILE})"
}

################################################################################
# CONFIGURATION DE GUACAMOLE
################################################################################

create_guacamole_properties() {
    log_section "Création de guacamole.properties"

    local props_file="${GUACAMOLE_HOME}/guacamole.properties"

    cat > "${props_file}" <<EOF
# Guacamole Configuration
# Generated on: $(date)

# Guacd
guacd-hostname: localhost
guacd-port: 4822

# MySQL/MariaDB
mysql-hostname: localhost
mysql-port: 3306
mysql-database: ${DB_NAME}
mysql-username: ${DB_USER}
mysql-password: ${DB_PASSWORD}

# Auto-populate database
mysql-auto-create-accounts: true
mysql-default-max-connections: 3
mysql-default-max-group-connections: 1
mysql-default-max-connections-per-user: 3
mysql-default-max-group-connections-per-user: 1

# Logging
mysql-user-required: true
EOF

    # Permissions restrictives
    chown root:${GUACD_USER} "${props_file}"
    chmod 640 "${props_file}"

    log_success "Fichier ${props_file} créé"
}

################################################################################
# CONFIGURATION UFW (FIREWALL)
################################################################################

configure_ufw() {
    log_section "Configuration du pare-feu UFW"

    log_info "Configuration des règles par défaut..."
    ufw --force default deny incoming
    ufw --force default allow outgoing

    log_info "Autorisation du port SSH: ${SSH_PORT}/tcp"
    ufw --force allow "${SSH_PORT}/tcp"

    log_info "Autorisation HTTP (80/tcp) pour Let's Encrypt"
    ufw --force allow 80/tcp

    log_info "Autorisation HTTPS (443/tcp)"
    ufw --force allow 443/tcp

    log_info "Activation du pare-feu..."
    ufw --force enable

    log_success "Pare-feu UFW configuré et activé"

    echo ""
    ufw status verbose | tee -a "${LOG_FILE}"
    echo ""
}

################################################################################
# CONFIGURATION HTTPS AVEC LET'S ENCRYPT
################################################################################

request_domain_info() {
    log_section "Configuration HTTPS avec Let's Encrypt"

    echo -e "${CYAN}Pour configurer HTTPS, vous devez disposer d'un nom de domaine pointant vers ce serveur.${NC}"
    echo ""

    read -r -p "Nom de domaine (ex: guac.exemple.fr): " DOMAIN_NAME

    if [ -z "$DOMAIN_NAME" ]; then
        log_error "Nom de domaine requis"
        return 1
    fi

    read -r -p "Adresse e-mail pour Let's Encrypt: " CERTBOT_EMAIL

    if [ -z "$CERTBOT_EMAIL" ]; then
        log_error "Adresse e-mail requise"
        return 1
    fi

    log_info "Domaine: ${DOMAIN_NAME}"
    log_info "E-mail: ${CERTBOT_EMAIL}"

    return 0
}

obtain_letsencrypt_certificate() {
    log_section "Obtention du certificat Let's Encrypt"

    # Vérifier si le certificat existe déjà
    if [ -d "/etc/letsencrypt/live/${DOMAIN_NAME}" ]; then
        log_warning "Certificat déjà présent pour ${DOMAIN_NAME}"
        if ! confirm "Renouveler le certificat?"; then
            log_info "Utilisation du certificat existant"
            return 0
        fi
    fi

    # Arrêter Tomcat temporairement pour libérer le port 80/443
    log_info "Arrêt temporaire de Tomcat..."
    systemctl stop tomcat10 || true

    # Obtenir le certificat
    log_info "Demande du certificat pour ${DOMAIN_NAME}..."

    certbot certonly \
        --standalone \
        --non-interactive \
        --agree-tos \
        --email "${CERTBOT_EMAIL}" \
        -d "${DOMAIN_NAME}" \
        --preferred-challenges http \
        --http-01-port 80 || {
            log_error "Échec de l'obtention du certificat"
            systemctl start tomcat10
            return 1
        }

    log_success "Certificat obtenu pour ${DOMAIN_NAME}"

    # Redémarrer Tomcat
    systemctl start tomcat10
}

create_tomcat_keystore() {
    log_section "Création du keystore pour Tomcat"

    local cert_dir="/etc/letsencrypt/live/${DOMAIN_NAME}"
    local keystore_file="${cert_dir}/keystore.p12"
    local keystore_password
    keystore_password=$(generate_password 24)

    # Créer le keystore PKCS12
    log_info "Création du keystore PKCS12..."

    openssl pkcs12 -export \
        -in "${cert_dir}/fullchain.pem" \
        -inkey "${cert_dir}/privkey.pem" \
        -out "${keystore_file}" \
        -name tomcat \
        -passout pass:"${keystore_password}" || die "Échec de la création du keystore"

    chmod 640 "${keystore_file}"
    chown root:tomcat "${keystore_file}"

    # Sauvegarder le mot de passe
    echo "${keystore_password}" > "${cert_dir}/keystore-password.txt"
    chmod 600 "${cert_dir}/keystore-password.txt"

    log_success "Keystore créé: ${keystore_file}"

    # Configurer Tomcat pour HTTPS
    configure_tomcat_https "${keystore_file}" "${keystore_password}"
}

configure_tomcat_https() {
    local keystore_file="$1"
    local keystore_password="$2"

    log_section "Configuration HTTPS dans Tomcat"

    local server_xml="/etc/tomcat10/server.xml"

    # Backup
    cp "${server_xml}" "${server_xml}.backup-$(date +%Y%m%d-%H%M%S)"

    # Vérifier si le connector HTTPS existe déjà
    if grep -q 'port="443"' "${server_xml}"; then
        log_warning "Connector HTTPS déjà présent dans server.xml"
        log_info "Veuillez vérifier manuellement: ${server_xml}"
        return 0
    fi

    # Ajouter le connector HTTPS avant la balise </Service>
    log_info "Ajout du connector HTTPS dans server.xml..."

    # Créer le connector
    local https_connector=$(cat <<EOF

    <!-- HTTPS Connector avec Let's Encrypt -->
    <Connector port="443" protocol="org.apache.coyote.http11.Http11NioProtocol"
               maxThreads="150" SSLEnabled="true"
               scheme="https" secure="true">
        <SSLHostConfig>
            <Certificate certificateKeystoreFile="${keystore_file}"
                         certificateKeystorePassword="${keystore_password}"
                         certificateKeystoreType="PKCS12" />
        </SSLHostConfig>
    </Connector>
EOF
)

    # Insérer avant </Service>
    sed -i "/<\/Service>/i ${https_connector}" "${server_xml}" || {
        log_error "Échec de la modification de server.xml"
        log_warning "Veuillez ajouter manuellement le connector HTTPS"
        return 1
    }

    # Permettre à Tomcat d'écouter sur le port 443 (< 1024)
    log_info "Configuration des capacités pour Tomcat (port 443)..."

    if command -v setcap >/dev/null 2>&1; then
        # Trouver le binaire Java utilisé par Tomcat
        local java_bin
        java_bin=$(readlink -f /usr/bin/java)

        setcap 'cap_net_bind_service=+ep' "${java_bin}" || {
            log_warning "Impossible de définir les capacités. Vous devrez peut-être utiliser authbind ou configurer iptables"
        }
    fi

    # Redirection 80 -> 443 dans server.xml
    log_info "Configuration de la redirection HTTP -> HTTPS..."

    # Chercher le connector port 8080 et le modifier pour écouter sur 80
    sed -i 's/port="8080"/port="80"/' "${server_xml}" || true

    # Redémarrer Tomcat
    log_info "Redémarrage de Tomcat..."
    systemctl restart tomcat10

    sleep 5

    if is_service_active tomcat10; then
        log_success "Tomcat redémarré avec HTTPS activé"
    else
        log_error "Tomcat n'a pas pu redémarrer. Vérifiez: journalctl -u tomcat10"
        return 1
    fi
}

setup_certbot_renewal() {
    log_section "Configuration du renouvellement automatique"

    # Créer un hook de renouvellement
    local renewal_hook="/etc/letsencrypt/renewal-hooks/deploy/tomcat-reload.sh"

    mkdir -p "$(dirname "${renewal_hook}")"

    cat > "${renewal_hook}" <<'EOF'
#!/bin/bash
# Hook de renouvellement Let's Encrypt pour Tomcat

DOMAIN="$RENEWED_DOMAINS"
CERT_DIR="/etc/letsencrypt/live/$DOMAIN"
KEYSTORE_FILE="${CERT_DIR}/keystore.p12"
KEYSTORE_PASSWORD=$(cat "${CERT_DIR}/keystore-password.txt")

# Recréer le keystore
openssl pkcs12 -export \
    -in "${CERT_DIR}/fullchain.pem" \
    -inkey "${CERT_DIR}/privkey.pem" \
    -out "${KEYSTORE_FILE}" \
    -name tomcat \
    -passout pass:"${KEYSTORE_PASSWORD}"

chmod 640 "${KEYSTORE_FILE}"
chown root:tomcat "${KEYSTORE_FILE}"

# Redémarrer Tomcat
systemctl restart tomcat10

logger -t certbot-renewal "Certificat renouvelé et Tomcat rechargé pour ${DOMAIN}"
EOF

    chmod +x "${renewal_hook}"

    log_success "Hook de renouvellement configuré"

    # Tester le renouvellement
    log_info "Test du renouvellement automatique..."
    certbot renew --dry-run 2>&1 | tee -a "${LOG_FILE}"

    log_success "Renouvellement automatique configuré"
}

configure_https_full() {
    if ! request_domain_info; then
        log_warning "Configuration HTTPS ignorée"
        return 1
    fi

    obtain_letsencrypt_certificate || return 1
    create_tomcat_keystore || return 1
    setup_certbot_renewal || return 1

    log_success "HTTPS configuré avec succès"
    log_info "URL Guacamole: https://${DOMAIN_NAME}/guacamole"
}

################################################################################
# HARDENING SYSTÈME
################################################################################

harden_ssh() {
    log_section "Durcissement de la configuration SSH"

    local sshd_config="/etc/ssh/sshd_config"

    # Backup
    cp "${sshd_config}" "${sshd_config}.backup-$(date +%Y%m%d-%H%M%S)"

    log_info "Application des paramètres de sécurité SSH..."

    # Fonction helper pour mettre à jour une directive
    update_sshd_directive() {
        local directive="$1"
        local value="$2"

        if grep -q "^${directive}" "${sshd_config}"; then
            sed -i "s/^${directive}.*/${directive} ${value}/" "${sshd_config}"
        elif grep -q "^#${directive}" "${sshd_config}"; then
            sed -i "s/^#${directive}.*/${directive} ${value}/" "${sshd_config}"
        else
            echo "${directive} ${value}" >> "${sshd_config}"
        fi
    }

    # Directives de sécurité
    update_sshd_directive "PermitRootLogin" "no"
    update_sshd_directive "PubkeyAuthentication" "yes"
    update_sshd_directive "PasswordAuthentication" "yes"  # Peut être changé en "no" si clés SSH configurées
    update_sshd_directive "PermitEmptyPasswords" "no"
    update_sshd_directive "X11Forwarding" "no"
    update_sshd_directive "MaxAuthTries" "3"
    update_sshd_directive "ClientAliveInterval" "300"
    update_sshd_directive "ClientAliveCountMax" "2"
    update_sshd_directive "Protocol" "2"

    # Tester la configuration
    if sshd -t; then
        systemctl reload sshd
        log_success "Configuration SSH durcie"
    else
        log_error "Erreur dans la configuration SSH"
        cp "${sshd_config}.backup-$(date +%Y%m%d-%H%M%S)" "${sshd_config}"
        return 1
    fi

    log_warning "PermitRootLogin est maintenant désactivé"
    log_warning "Assurez-vous d'avoir un utilisateur avec sudo avant de vous déconnecter!"
}

configure_fail2ban() {
    log_section "Configuration de Fail2ban"

    # Configuration SSH jail
    local ssh_jail="/etc/fail2ban/jail.d/sshd.conf"

    cat > "${ssh_jail}" <<EOF
[sshd]
enabled = true
port = ${SSH_PORT}
filter = sshd
logpath = /var/log/auth.log
maxretry = 3
bantime = 3600
findtime = 600
EOF

    log_info "Jail SSH créé: ${ssh_jail}"

    # Configuration jail Guacamole (basique)
    local guacamole_jail="/etc/fail2ban/jail.d/guacamole.conf"

    cat > "${guacamole_jail}" <<EOF
[guacamole]
enabled = true
port = http,https
filter = guacamole
logpath = /var/log/tomcat10/catalina.out
maxretry = 5
bantime = 3600
findtime = 600
EOF

    # Créer le filtre Guacamole
    local guacamole_filter="/etc/fail2ban/filter.d/guacamole.conf"

    cat > "${guacamole_filter}" <<EOF
[Definition]
failregex = Authentication attempt from <HOST> for user "[^"]*" failed\.
            Login failed for user "[^"]*"\. Remote address: <HOST>
ignoreregex =
EOF

    log_info "Filtre Guacamole créé: ${guacamole_filter}"

    # Redémarrer Fail2ban
    systemctl enable fail2ban
    systemctl restart fail2ban

    if is_service_active fail2ban; then
        log_success "Fail2ban configuré et actif"
    else
        log_warning "Fail2ban n'a pas pu démarrer"
    fi
}

configure_sysctl_security() {
    log_section "Configuration des paramètres sysctl de sécurité"

    local sysctl_file="/etc/sysctl.d/99-guacamole-security.conf"

    cat > "${sysctl_file}" <<EOF
# Paramètres de sécurité réseau
# Généré par le script d'installation Guacamole

# Protection SYN flood
net.ipv4.tcp_syncookies = 1
net.ipv4.tcp_max_syn_backlog = 2048
net.ipv4.tcp_synack_retries = 2
net.ipv4.tcp_syn_retries = 5

# Ignore ICMP redirects
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv6.conf.all.accept_redirects = 0
net.ipv6.conf.default.accept_redirects = 0

# Ignore send redirects
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.default.send_redirects = 0

# Disable source packet routing
net.ipv4.conf.all.accept_source_route = 0
net.ipv4.conf.default.accept_source_route = 0
net.ipv6.conf.all.accept_source_route = 0
net.ipv6.conf.default.accept_source_route = 0

# Ignore ICMP ping broadcasts
net.ipv4.icmp_echo_ignore_broadcasts = 1

# Ignore bogus ICMP errors
net.ipv4.icmp_ignore_bogus_error_responses = 1

# Enable reverse path filtering
net.ipv4.conf.all.rp_filter = 1
net.ipv4.conf.default.rp_filter = 1

# Log martian packets
net.ipv4.conf.all.log_martians = 1
net.ipv4.conf.default.log_martians = 1

# Disable IPv6 if not needed
# net.ipv6.conf.all.disable_ipv6 = 1
# net.ipv6.conf.default.disable_ipv6 = 1

# Increase system file descriptor limit
fs.file-max = 65535

# Kernel hardening
kernel.dmesg_restrict = 1
kernel.kptr_restrict = 2
EOF

    log_info "Fichier sysctl créé: ${sysctl_file}"

    # Appliquer les paramètres
    sysctl -p "${sysctl_file}" 2>&1 | tee -a "${LOG_FILE}"

    log_success "Paramètres sysctl de sécurité appliqués"
}

enable_unattended_upgrades() {
    log_section "Activation des mises à jour automatiques"

    # Configurer unattended-upgrades
    local auto_upgrades="/etc/apt/apt.conf.d/20auto-upgrades"

    cat > "${auto_upgrades}" <<EOF
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "7";
EOF

    # Configurer pour les mises à jour de sécurité uniquement
    local unattended_config="/etc/apt/apt.conf.d/50unattended-upgrades"

    if [ -f "${unattended_config}" ]; then
        # S'assurer que les mises à jour de sécurité Debian sont activées
        sed -i 's|//.*"origin=Debian,codename=${distro_codename}-security";|        "origin=Debian,codename=${distro_codename}-security";|' "${unattended_config}" || true

        # Activer le reboot automatique si nécessaire (optionnel)
        sed -i 's|//Unattended-Upgrade::Automatic-Reboot "false";|Unattended-Upgrade::Automatic-Reboot "false";|' "${unattended_config}" || true
    fi

    log_success "Mises à jour automatiques de sécurité activées"
}

apply_all_hardening() {
    harden_ssh
    configure_fail2ban
    configure_sysctl_security
    enable_unattended_upgrades

    log_success "Durcissement système appliqué"
}

################################################################################
# SAUVEGARDES AUTOMATIQUES
################################################################################

create_backup_script() {
    log_section "Configuration des sauvegardes automatiques"

    mkdir -p "${BACKUP_DIR}"/{sql,config}

    local backup_script="/usr/local/bin/guacamole-backup.sh"

    cat > "${backup_script}" <<EOF
#!/bin/bash
# Script de sauvegarde Guacamole
# Généré automatiquement

set -euo pipefail

BACKUP_DIR="${BACKUP_DIR}"
RETENTION_DAYS=${BACKUP_RETENTION_DAYS}
DATE=\$(date +%Y%m%d-%H%M%S)

# Sauvegarde SQL
echo "Sauvegarde de la base de données ${DB_NAME}..."
mysqldump -u root ${DB_NAME} | gzip > "\${BACKUP_DIR}/sql/guacamole_db-\${DATE}.sql.gz"

# Sauvegarde configuration
echo "Sauvegarde de ${GUACAMOLE_HOME}..."
tar -czf "\${BACKUP_DIR}/config/guacamole-config-\${DATE}.tar.gz" ${GUACAMOLE_HOME}

# Nettoyage des anciennes sauvegardes
echo "Nettoyage des sauvegardes de plus de \${RETENTION_DAYS} jours..."
find "\${BACKUP_DIR}/sql" -name "*.sql.gz" -mtime +\${RETENTION_DAYS} -delete
find "\${BACKUP_DIR}/config" -name "*.tar.gz" -mtime +\${RETENTION_DAYS} -delete

echo "Sauvegarde terminée: \${DATE}"
EOF

    chmod +x "${backup_script}"

    log_success "Script de sauvegarde créé: ${backup_script}"

    # Créer un timer systemd
    create_backup_timer
}

create_backup_timer() {
    log_info "Création du timer systemd pour les sauvegardes..."

    # Service
    cat > /etc/systemd/system/guacamole-backup.service <<EOF
[Unit]
Description=Guacamole Backup Service
After=mariadb.service

[Service]
Type=oneshot
ExecStart=/usr/local/bin/guacamole-backup.sh
User=root
EOF

    # Timer (quotidien à 2h du matin)
    cat > /etc/systemd/system/guacamole-backup.timer <<EOF
[Unit]
Description=Guacamole Daily Backup Timer

[Timer]
OnCalendar=daily
OnCalendar=02:00
Persistent=true

[Install]
WantedBy=timers.target
EOF

    systemctl daemon-reload
    systemctl enable guacamole-backup.timer
    systemctl start guacamole-backup.timer

    log_success "Timer de sauvegarde activé (quotidien à 2h00)"
}

################################################################################
# FONCTIONS D'INFORMATIONS ET TESTS
################################################################################

display_access_info() {
    log_section "Informations d'accès Guacamole"

    local protocol="http"
    local port="8080"
    local url_path="/guacamole"

    if [ -n "${DOMAIN_NAME}" ]; then
        protocol="https"
        port=""
        echo -e "${GREEN}URL Guacamole:${NC} ${protocol}://${DOMAIN_NAME}${url_path}"
    else
        local ip
        ip=$(hostname -I | awk '{print $1}')
        echo -e "${GREEN}URL Guacamole:${NC} ${protocol}://${ip}:${port}${url_path}"
    fi

    echo ""
    echo -e "${CYAN}Connexion par défaut:${NC}"
    echo -e "  Utilisateur: ${WHITE}guacadmin${NC}"
    echo -e "  Mot de passe: ${WHITE}guacadmin${NC}"
    echo ""
    echo -e "${RED}⚠️  IMPORTANT: Changez le mot de passe par défaut immédiatement!${NC}"
    echo ""

    if [ "${SSH_PORT}" -ne 22 ]; then
        echo -e "${YELLOW}⚠️  Port SSH configuré: ${SSH_PORT}${NC}"
        echo -e "${YELLOW}   Mettez à jour vos clients SSH: ssh -p ${SSH_PORT} user@host${NC}"
        echo ""
    fi

    echo -e "${CYAN}Configuration:${NC}"
    echo -e "  GUACAMOLE_HOME: ${GUACAMOLE_HOME}"
    echo -e "  Base de données: ${DB_NAME}"
    echo -e "  Credentials DB: ${DB_CREDENTIALS_FILE}"

    if [ -n "${DOMAIN_NAME}" ]; then
        echo -e "  Certificats TLS: /etc/letsencrypt/live/${DOMAIN_NAME}/"
    fi

    echo -e "  Logs: /var/log/tomcat10/, /var/log/guacamole-install.log"
    echo -e "  Sauvegardes: ${BACKUP_DIR}"
    echo ""
}

run_health_checks() {
    log_section "Tests de santé du système"

    local all_ok=true

    # Vérifier guacd
    echo -n "Vérification du service guacd... "
    if is_service_active guacd; then
        echo -e "${GREEN}OK${NC}"
    else
        echo -e "${RED}ERREUR${NC}"
        all_ok=false
    fi

    # Vérifier Tomcat
    echo -n "Vérification du service Tomcat... "
    if is_service_active tomcat10; then
        echo -e "${GREEN}OK${NC}"
    else
        echo -e "${RED}ERREUR${NC}"
        all_ok=false
    fi

    # Vérifier MariaDB
    echo -n "Vérification du service MariaDB... "
    if is_service_active mariadb; then
        echo -e "${GREEN}OK${NC}"
    else
        echo -e "${RED}ERREUR${NC}"
        all_ok=false
    fi

    # Vérifier le port guacd
    echo -n "Vérification du port guacd (4822)... "
    if netstat -tuln 2>/dev/null | grep -q ':4822' || ss -tuln 2>/dev/null | grep -q ':4822'; then
        echo -e "${GREEN}OK${NC}"
    else
        echo -e "${RED}ERREUR${NC}"
        all_ok=false
    fi

    # Vérifier UFW
    echo -n "Vérification du pare-feu UFW... "
    if is_service_active ufw; then
        echo -e "${GREEN}OK${NC}"
    else
        echo -e "${YELLOW}WARNING${NC}"
    fi

    # Vérifier Fail2ban
    echo -n "Vérification de Fail2ban... "
    if is_service_active fail2ban; then
        echo -e "${GREEN}OK${NC}"
    else
        echo -e "${YELLOW}WARNING${NC}"
    fi

    echo ""

    if $all_ok; then
        log_success "Tous les services critiques sont opérationnels"
    else
        log_error "Certains services critiques ont des problèmes"
        return 1
    fi
}

show_logs() {
    log_section "Visualisation des logs"

    echo "1) Logs guacd (journalctl)"
    echo "2) Logs Tomcat (catalina.out)"
    echo "3) Logs installation (guacamole-install.log)"
    echo "4) Logs MariaDB"
    echo "5) Retour au menu"
    echo ""

    local choice
    read -r -p "Votre choix [1-5]: " choice

    case "$choice" in
        1)
            journalctl -u guacd -n 50 --no-pager
            ;;
        2)
            if [ -f /var/log/tomcat10/catalina.out ]; then
                tail -n 50 /var/log/tomcat10/catalina.out
            else
                journalctl -u tomcat10 -n 50 --no-pager
            fi
            ;;
        3)
            tail -n 50 "${LOG_FILE}"
            ;;
        4)
            journalctl -u mariadb -n 50 --no-pager
            ;;
        5)
            return
            ;;
        *)
            log_error "Choix invalide"
            ;;
    esac

    echo ""
    read -r -p "Appuyez sur Entrée pour continuer..."
}

################################################################################
# FONCTIONS DE GESTION
################################################################################

update_guacamole() {
    log_section "Mise à jour de Guacamole"

    log_warning "Cette fonctionnalité nécessite une version spécifique"
    log_info "Version actuelle: ${GUACAMOLE_VERSION}"

    read -r -p "Entrez la nouvelle version (ex: 1.6.1): " new_version

    if [ -z "$new_version" ]; then
        log_error "Version non spécifiée"
        return 1
    fi

    log_info "Mise à jour vers la version ${new_version}..."
    log_warning "Cette opération n'est pas implémentée dans cette version du script"
    log_info "Veuillez consulter la documentation officielle Apache Guacamole"

    read -r -p "Appuyez sur Entrée pour continuer..."
}

regenerate_certificate() {
    log_section "Régénération du certificat Let's Encrypt"

    if [ -z "${DOMAIN_NAME}" ]; then
        log_error "Aucun domaine configuré"
        if ! request_domain_info; then
            return 1
        fi
    fi

    log_info "Régénération du certificat pour: ${DOMAIN_NAME}"

    # Forcer le renouvellement
    certbot renew --force-renewal --cert-name "${DOMAIN_NAME}"

    # Recréer le keystore
    create_tomcat_keystore

    # Redémarrer Tomcat
    systemctl restart tomcat10

    log_success "Certificat régénéré et Tomcat rechargé"

    read -r -p "Appuyez sur Entrée pour continuer..."
}

create_guacamole_user() {
    log_section "Création d'un utilisateur Guacamole"

    echo -e "${CYAN}Cette fonctionnalité permet de créer un utilisateur directement dans la base de données.${NC}"
    echo -e "${YELLOW}Attention: Il est recommandé de créer les utilisateurs via l'interface web.${NC}"
    echo ""

    if ! confirm "Continuer?"; then
        return 0
    fi

    local username
    local password
    local password_hash

    read -r -p "Nom d'utilisateur: " username
    read -r -sp "Mot de passe: " password
    echo ""

    if [ -z "$username" ] || [ -z "$password" ]; then
        log_error "Nom d'utilisateur et mot de passe requis"
        return 1
    fi

    # Créer le hash du mot de passe (SHA-256 hex)
    password_hash=$(echo -n "$password" | openssl dgst -sha256 -binary | xxd -p -c 256)

    # Insérer dans la base de données
    mysql -u root "${DB_NAME}" <<EOF
INSERT INTO guacamole_entity (name, type)
VALUES ('${username}', 'USER');

INSERT INTO guacamole_user (entity_id, password_hash, password_salt, password_date)
VALUES (
    (SELECT entity_id FROM guacamole_entity WHERE name = '${username}'),
    unhex('${password_hash}'),
    NULL,
    NOW()
);
EOF

    if [ $? -eq 0 ]; then
        log_success "Utilisateur '${username}' créé avec succès"
    else
        log_error "Échec de la création de l'utilisateur"
        return 1
    fi

    read -r -p "Appuyez sur Entrée pour continuer..."
}

run_manual_backup() {
    log_section "Sauvegarde manuelle"

    if [ -f /usr/local/bin/guacamole-backup.sh ]; then
        log_info "Lancement de la sauvegarde..."
        /usr/local/bin/guacamole-backup.sh
        log_success "Sauvegarde terminée"
    else
        log_error "Script de sauvegarde introuvable"
    fi

    read -r -p "Appuyez sur Entrée pour continuer..."
}

uninstall_guacamole() {
    log_section "Désinstallation de Guacamole"

    echo -e "${RED}ATTENTION: Cette action va supprimer Guacamole et toutes ses données!${NC}"
    echo -e "${RED}Les sauvegardes dans ${BACKUP_DIR} seront conservées.${NC}"
    echo ""

    if ! confirm "Êtes-vous VRAIMENT sûr de vouloir désinstaller Guacamole?"; then
        log_info "Désinstallation annulée"
        return 0
    fi

    log_info "Désinstallation en cours..."

    # Arrêter les services
    systemctl stop guacd 2>/dev/null || true
    systemctl stop tomcat10 2>/dev/null || true
    systemctl disable guacd 2>/dev/null || true

    # Supprimer les services
    rm -f /etc/systemd/system/guacd.service
    rm -f /etc/systemd/system/guacamole-backup.service
    rm -f /etc/systemd/system/guacamole-backup.timer
    systemctl daemon-reload

    # Supprimer les fichiers
    rm -rf "${GUACAMOLE_HOME}"
    rm -f "${TOMCAT_WEBAPPS}/guacamole.war"
    rm -rf "${TOMCAT_WEBAPPS}/guacamole"
    rm -f /usr/local/sbin/guacd
    rm -rf "${GUACAMOLE_SRC}/guacamole-server-${GUACAMOLE_VERSION}"

    # Supprimer la base de données
    if confirm "Supprimer aussi la base de données ${DB_NAME}?"; then
        mysql -u root <<-EOF
			DROP DATABASE IF EXISTS ${DB_NAME};
			DROP USER IF EXISTS '${DB_USER}'@'localhost';
			FLUSH PRIVILEGES;
		EOF
        log_info "Base de données supprimée"
    fi

    # Supprimer l'utilisateur système
    if id "${GUACD_USER}" >/dev/null 2>&1; then
        userdel "${GUACD_USER}" 2>/dev/null || true
    fi

    log_success "Guacamole désinstallé"
    log_info "Les sauvegardes sont conservées dans: ${BACKUP_DIR}"
    log_info "Pour supprimer complètement, exécutez: rm -rf ${BACKUP_DIR}"

    read -r -p "Appuyez sur Entrée pour continuer..."
}

################################################################################
# INSTALLATION COMPLÈTE
################################################################################

full_installation() {
    log_section "Installation complète de Guacamole ${GUACAMOLE_VERSION}"

    # Vérifications préalables
    check_root
    check_debian_version
    check_internet_connection

    # Configuration SSH
    configure_ssh_port

    # Installation des dépendances
    install_all_dependencies

    # Compilation de guacamole-server
    compile_guacamole_server

    # Configuration guacd
    create_guacd_user
    create_guacd_service

    # Installation Tomcat
    install_tomcat
    configure_tomcat_guacamole_home

    # Installation guacamole-client
    create_guacamole_structure
    install_guacamole_client

    # Configuration base de données
    secure_mariadb
    create_guacamole_database

    # Configuration Guacamole
    create_guacamole_properties

    # Redémarrer Tomcat pour charger Guacamole
    log_info "Redémarrage de Tomcat pour charger Guacamole..."
    systemctl restart tomcat10
    sleep 5

    # Configuration réseau et sécurité
    configure_ufw
    apply_ssh_configuration

    # HTTPS (optionnel)
    echo ""
    if confirm "Configurer HTTPS avec Let's Encrypt?"; then
        configure_https_full
    else
        log_warning "HTTPS non configuré. Guacamole sera accessible en HTTP (non recommandé en production)"
    fi

    # Hardening
    echo ""
    if confirm "Appliquer le durcissement système (recommandé)?"; then
        apply_all_hardening
    fi

    # Sauvegardes
    echo ""
    if confirm "Configurer les sauvegardes automatiques?"; then
        echo ""
        echo "Rétention des sauvegardes:"
        echo "1) 7 jours"
        echo "2) 14 jours"
        echo "3) 30 jours"
        read -r -p "Choix [1-3]: " retention_choice

        case "$retention_choice" in
            1) BACKUP_RETENTION_DAYS=7 ;;
            2) BACKUP_RETENTION_DAYS=14 ;;
            3) BACKUP_RETENTION_DAYS=30 ;;
            *) BACKUP_RETENTION_DAYS=7 ;;
        esac

        create_backup_script
    fi

    # Tests de santé
    run_health_checks

    # Affichage final
    display_final_summary
}

display_final_summary() {
    clear
    echo -e "${GREEN}"
    echo "╔════════════════════════════════════════════════════════════════╗"
    echo "║                                                                ║"
    echo "║        Installation de Guacamole ${GUACAMOLE_VERSION} terminée avec succès! ✔       ║"
    echo "║                                                                ║"
    echo "╚════════════════════════════════════════════════════════════════╝"
    echo -e "${NC}"
    echo ""

    display_access_info

    echo -e "${CYAN}Services installés:${NC}"
    echo "  ✔ guacamole-server ${GUACAMOLE_VERSION}"
    echo "  ✔ guacamole-client ${GUACAMOLE_VERSION}"
    echo "  ✔ Apache Tomcat 10"
    echo "  ✔ MariaDB"
    echo "  ✔ UFW (pare-feu)"
    echo "  ✔ Fail2ban"

    if [ -n "${DOMAIN_NAME}" ]; then
        echo "  ✔ Let's Encrypt (${DOMAIN_NAME})"
    fi

    echo ""
    echo -e "${CYAN}Prochaines étapes:${NC}"
    echo "  1. Connectez-vous à l'interface web Guacamole"
    echo "  2. Changez le mot de passe par défaut (guacadmin/guacadmin)"
    echo "  3. Configurez vos connexions RDP/VNC/SSH"
    echo "  4. Créez des utilisateurs supplémentaires"

    if [ "${SSH_PORT}" -ne 22 ]; then
        echo ""
        echo -e "${RED}⚠️  IMPORTANT: Le port SSH a été changé vers ${SSH_PORT}${NC}"
        echo -e "${RED}   Testez la connexion SSH MAINTENANT avant de fermer cette session!${NC}"
        echo -e "${RED}   Commande: ssh -p ${SSH_PORT} votre_utilisateur@$(hostname -I | awk '{print $1}')${NC}"
    fi

    echo ""
    echo -e "${CYAN}Documentation:${NC}"
    echo "  - Guacamole: https://guacamole.apache.org/doc/gug/"
    echo "  - Logs: ${LOG_FILE}"
    echo ""

    log_success "Installation terminée!"
}

################################################################################
# MENU INTERACTIF
################################################################################

show_banner() {
    clear
    echo -e "${CYAN}"
    echo "╔════════════════════════════════════════════════════════════════╗"
    echo "║                                                                ║"
    echo "║           Apache Guacamole ${GUACAMOLE_VERSION} - Installateur              ║"
    echo "║                    Debian 13 (Trixie)                          ║"
    echo "║                                                                ║"
    echo "║                    Version ${SCRIPT_VERSION}                                  ║"
    echo "╚════════════════════════════════════════════════════════════════╝"
    echo -e "${NC}"
    echo ""
}

show_menu() {
    show_banner

    echo -e "${WHITE}Options disponibles:${NC}"
    echo ""
    echo "  ${GREEN}1)${NC} Installation complète"
    echo "  ${BLUE}2)${NC} Mise à jour de Guacamole"
    echo "  ${BLUE}3)${NC} Régénérer le certificat Let's Encrypt"
    echo "  ${BLUE}4)${NC} Créer un utilisateur Guacamole"
    echo ""
    echo "  ${YELLOW}5)${NC} Afficher les informations d'accès"
    echo "  ${YELLOW}6)${NC} Tests de santé du système"
    echo "  ${YELLOW}7)${NC} Visualiser les logs"
    echo ""
    echo "  ${CYAN}8)${NC} Lancer une sauvegarde manuelle"
    echo ""
    echo "  ${RED}9)${NC} Désinstaller Guacamole"
    echo ""
    echo "  ${WHITE}0)${NC} Quitter"
    echo ""
}

main_menu() {
    while true; do
        show_menu

        local choice
        read -r -p "Votre choix [0-9]: " choice

        case "$choice" in
            1)
                full_installation
                read -r -p "Appuyez sur Entrée pour continuer..."
                ;;
            2)
                update_guacamole
                ;;
            3)
                regenerate_certificate
                ;;
            4)
                create_guacamole_user
                ;;
            5)
                display_access_info
                read -r -p "Appuyez sur Entrée pour continuer..."
                ;;
            6)
                run_health_checks
                read -r -p "Appuyez sur Entrée pour continuer..."
                ;;
            7)
                show_logs
                ;;
            8)
                run_manual_backup
                ;;
            9)
                uninstall_guacamole
                ;;
            0)
                log_info "Au revoir!"
                exit 0
                ;;
            *)
                log_error "Choix invalide"
                sleep 2
                ;;
        esac
    done
}

################################################################################
# POINT D'ENTRÉE PRINCIPAL
################################################################################

main() {
    initialize_log

    # Si des arguments sont passés au script
    if [ $# -gt 0 ]; then
        case "$1" in
            --install)
                check_root
                full_installation
                ;;
            --uninstall)
                check_root
                uninstall_guacamole
                ;;
            --health)
                run_health_checks
                ;;
            --backup)
                check_root
                run_manual_backup
                ;;
            --help|-h)
                echo "Usage: $0 [option]"
                echo ""
                echo "Options:"
                echo "  --install      Installation complète automatique"
                echo "  --uninstall    Désinstallation de Guacamole"
                echo "  --health       Tests de santé du système"
                echo "  --backup       Sauvegarde manuelle"
                echo "  --help, -h     Afficher cette aide"
                echo ""
                echo "Sans option: affiche le menu interactif"
                exit 0
                ;;
            *)
                log_error "Option inconnue: $1"
                echo "Utilisez --help pour voir les options disponibles"
                exit 1
                ;;
        esac
    else
        # Mode interactif
        check_root
        main_menu
    fi
}

# Lancer le script
main "$@"
