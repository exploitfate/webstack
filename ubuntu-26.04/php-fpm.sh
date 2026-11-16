#!/usr/bin/env bash

#echo "Provision-script user: `whoami`"

# bomb on any error
set -e

# import functions
[ -e "/lib/lsb/init-functions" ] && . /lib/lsb/init-functions

# fix terminfo
# http://ashberlin.co.uk/blog/2010/08/24/color-in-ubuntu-init-scripts/
if [[ $(infocmp | grep 'hpa=') == "" ]]; then
  (infocmp; printf '\thpa=\\E[%sG,\n' %i%p1%d) > tmp-${$}.tic\
    && tic -s tmp-$$.tic -o /etc/terminfo\
    && rm tmp-$$.tic\
    && exec $0 $*
fi

PromptDefaultValue() {
    local QUESTION=$1
    local DEFAULT_VALUE=$2

    if [ -z "$DEFAULT_VALUE" ]; then
        echo "$QUESTION: "
    else
        echo "$QUESTION [ $DEFAULT_VALUE ]: "
    fi
}

echo ''


## Get server domain name
NGINX_DOMAIN=""
while [ -z "$NGINX_DOMAIN" ]
do
  echo -n "Get server domain name. WARNING: domain.com and www.domain.com should be created already : "
  read NGINX_DOMAIN
done

## Get server domain name
GIT_REPO_URL=""
while [ -z "$GIT_REPO_URL" ]
do
  echo -n "Enter git repo to clone : "
  read GIT_REPO_URL
done

MYSQL_APP_HOSTNAME=""

while [ -z "$MYSQL_APP_HOSTNAME" ]
do
  echo -n "Enter mysql app ip address or hostname : "
  read MYSQL_APP_HOSTNAME
done

MYSQL_APP_DATABASE=""

while [ -z "$MYSQL_APP_DATABASE" ]
do
  echo -n "Enter mysql app database name : "
  read MYSQL_APP_DATABASE
done


MYSQL_APP_USER=""

while [ -z "$MYSQL_APP_USER" ]
do
  echo -n "Enter mysql app user name : "
  read MYSQL_APP_USER
done

MYSQL_APP_USER_PASSWORD=""

while [ -z "$MYSQL_APP_USER_PASSWORD" ]
do
  echo -n "Enter mysql app user password : "
  read MYSQL_APP_USER_PASSWORD
done

echo ''

log_action_begin_msg "Check become root with sudo permission "
sudo whoami > /dev/null 2>&1
log_action_end_msg $?

# To silent install/upgrade use
# sudo DEBIAN_FRONTEND=noninteractive apt-get upgrade
# or set global
# sudo dpkg-reconfigure debconf --frontend=noninteractive

log_action_begin_msg "Configure timezone"
sudo timedatectl set-timezone Etc/UTC --no-ask-password
log_action_end_msg $?

log_action_begin_msg "Update list of available packages"
sudo DEBIAN_FRONTEND=noninteractive apt-get update -qq
log_action_end_msg $?

log_action_begin_msg "Upgrade the system by installing/upgrading packages"
sudo DEBIAN_FRONTEND=noninteractive apt-get upgrade -qq -y > /dev/null 2>&1
log_action_end_msg $?


log_action_begin_msg "Install php-fpm server and php-cli software"
sudo DEBIAN_FRONTEND=noninteractive apt-get install -qq -y php-fpm php-cli php-bcmath php-mbstring php-curl php-zip php-intl php-mysql php-memcache php-xml > /dev/null 2>&1
log_action_end_msg $?


log_action_begin_msg "Install memcached software"
sudo DEBIAN_FRONTEND=noninteractive apt-get install -qq -y memcached > /dev/null 2>&1
log_action_end_msg $?

log_action_begin_msg "Install redis-server software"
sudo DEBIAN_FRONTEND=noninteractive apt-get install -qq -y redis-server > /dev/null 2>&1
log_action_end_msg $?

log_action_begin_msg "Install additional software"
sudo DEBIAN_FRONTEND=noninteractive apt-get install -qq -y zip unzip htop iotop git curl cron > /dev/null 2>&1
log_action_end_msg $?

log_action_begin_msg "Detect installed php version"
PHP_VERSION=$(php -r 'echo PHP_MAJOR_VERSION.".".PHP_MINOR_VERSION;')
log_action_end_msg $?

log_action_begin_msg "Create php nginx module to hide php version"
FILE="/etc/php/$PHP_VERSION/mods-available/nginx.ini"
if [[ -f "$FILE" ]]; then
  log_failure_msg "File $FILE exists already. Skip"
else
  echo '
cgi.fix_pathinfo= 0
expose_php = Off
' | sudo tee $FILE > /dev/null 2>&1
fi
log_action_end_msg $?

log_action_begin_msg "Enable php nginx module"
sudo phpenmod nginx
log_action_end_msg $?

log_action_begin_msg "Create php-override module to increase filesize limits"
FILE="/etc/php/$PHP_VERSION/mods-available/php-override.ini"
if [[ -f "$FILE" ]]; then
  log_failure_msg "File $FILE exists already. Skip"
else
  echo '
memory_limit = 512M
post_max_size = 128M
upload_max_filesize = 128M
' | sudo tee $FILE > /dev/null 2>&1
fi
log_action_end_msg $?

log_action_begin_msg "Enable php php-override module"
sudo phpenmod php-override
log_action_end_msg $?

log_action_begin_msg "Generate deploy ssh key for www-data user"
FILE="/var/www/.ssh/id_ed25519"
FILE_PUB=$FILE.pub
if sudo -u www-data test -f "$FILE"; then
  log_failure_msg "File $FILE and $FILE_PUB exists already. Skip"
else
  sudo -u www-data bash -c "ssh-keygen -q -t ed25519 -C www-data@$NGINX_DOMAIN"
fi
log_action_end_msg $?


echo "Copy and add deploy key to repo before continue"
echo '==============================================================================================================='
echo ' '
sudo -u www-data bash -c "cat ~/.ssh/id_ed25519.pub"
echo ' '
echo '==============================================================================================================='


echo -n "Press Enter to continue"
read READY_TO_CONTINUE

log_action_begin_msg "Create /var/www/$NGINX_DOMAIN dirs if not exists yet"
sudo -u www-data bash -c "mkdir -p /var/www/$NGINX_DOMAIN/html /var/www/$NGINX_DOMAIN/log"
log_action_end_msg $?


log_action_begin_msg "Git clone repo"
cd /var/www/$NGINX_DOMAIN
sudo -u www-data bash -c "git clone $GIT_REPO_URL html > /dev/null 2>&1"
log_action_end_msg $?


cd /var/www/$NGINX_DOMAIN/html
log_action_begin_msg "Download composer.phar"
sudo -u www-data bash -c "curl -sS https://getcomposer.org/installer | php -- > /dev/null 2>&1"
log_action_end_msg $?

log_action_begin_msg "Install composer packages"
sudo -u www-data bash -c "php composer.phar i -o --ignore-platform-reqs > /dev/null 2>&1"
log_action_end_msg $?

log_action_begin_msg "init app"
sudo -u www-data bash -c "/var/www/$NGINX_DOMAIN/html/init --env=Development --overwrite=y > /dev/null 2>&1"
log_action_end_msg $?

log_action_begin_msg "Set mysql connection config host and database"
sudo -u www-data bash -c "sed -i 's#mysql:host=localhost;dbname=db#mysql:host=$MYSQL_APP_HOSTNAME;dbname=$MYSQL_APP_DATABASE#g' /var/www/$NGINX_DOMAIN/html/common/config/main-local.php"
log_action_end_msg $?

log_action_begin_msg "Set mysql connection config user"
sudo -u www-data bash -c "sed -i 's#mysql_user#$MYSQL_APP_USER#g' /var/www/$NGINX_DOMAIN/html/common/config/main-local.php"
log_action_end_msg $?

log_action_begin_msg "Set mysql connection config password"
sudo -u www-data bash -c "sed -i 's#mysql_password#$MYSQL_APP_USER_PASSWORD#g' /var/www/$NGINX_DOMAIN/html/common/config/main-local.php"
log_action_end_msg $?

log_action_begin_msg "Download maxmind dbs"
sudo -u www-data bash -c "/var/www/$NGINX_DOMAIN/html/yii cron/max-mind"
log_action_end_msg $?

log_action_begin_msg "Run mysql migration"
sudo -u www-data bash -c "./yii migrate --interactive=0 > /dev/null 2>&1"
log_action_end_msg $?

sudo -u www-data bash -c "crontab -l > ~/tempcrontask 2>/dev/null || true"
sudo -u www-data bash -c "echo '0 7 * * * /var/www/$NGINX_DOMAIN/html/yii cron/max-mind' | tee -a ~/tempcrontask > /dev/null 2>&1"
log_action_begin_msg "Add crontab job to update maxmind db periodicaly"
sudo -u www-data bash -c "crontab ~/tempcrontask"
log_action_end_msg $?
sudo -u www-data bash -c "rm ~/tempcrontask"

log_action_begin_msg "Add bash alias \"deploy\""
sudo -u www-data bash -c "echo ''; echo 'alias deploy=\"git -C /var/www/'$NGINX_DOMAIN'/html pull && php /var/www/'$NGINX_DOMAIN'/html/composer.phar --working-dir=/var/www/'$NGINX_DOMAIN'/html/ install -o && /var/www/'$NGINX_DOMAIN'/html/yii migrate <<< y && /var/www/'$NGINX_DOMAIN'/html/yii cache/flush-schema <<< y\"' | tee -a /var/www/.bashrc > /dev/null 2>&1"
log_action_end_msg $?
