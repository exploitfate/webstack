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

MYSQL_SUPER_USER=""
MYSQL_SUPER_USER_DEFAULT="sshroot"

while [ -z "$MYSQL_SUPER_USER" ]
do
  echo -n $(PromptDefaultValue "Enter mysql superuser name : " $MYSQL_SUPER_USER_DEFAULT)
  read MYSQL_SUPER_USER

  if [ -z "$MYSQL_SUPER_USER" ]; then
    MYSQL_SUPER_USER=$MYSQL_SUPER_USER_DEFAULT
  fi
done

MYSQL_SUPER_USER_PASSWORD=""
MYSQL_SUPER_USER_PASSWORD_DEFAULT=$(openssl rand -base64 12)

while [ -z "$MYSQL_SUPER_USER_PASSWORD" ]
do
  echo -n $(PromptDefaultValue "Enter mysql superuser password : " $MYSQL_SUPER_USER_PASSWORD_DEFAULT)
  read MYSQL_SUPER_USER_PASSWORD

  if [ -z "$MYSQL_SUPER_USER_PASSWORD" ]; then
    MYSQL_SUPER_USER_PASSWORD=$MYSQL_SUPER_USER_PASSWORD_DEFAULT
  fi
done

MYSQL_APP_DATABASE=""
MYSQL_APP_DATABASE_DEFAULT="appdb"

while [ -z "$MYSQL_APP_DATABASE" ]
do
  echo -n $(PromptDefaultValue "Enter app database name : " $MYSQL_APP_DATABASE_DEFAULT)
  read MYSQL_APP_DATABASE

  if [ -z "$MYSQL_APP_DATABASE" ]; then
    MYSQL_APP_DATABASE=$MYSQL_APP_DATABASE_DEFAULT
  fi
done


MYSQL_APP_USER=""
MYSQL_APP_USER_DEFAULT="appuser"

while [ -z "$MYSQL_APP_USER" ]
do
  echo -n $(PromptDefaultValue "Enter mysql app user name : " $MYSQL_APP_USER_DEFAULT)
  read MYSQL_APP_USER

  if [ -z "$MYSQL_APP_USER" ]; then
    MYSQL_APP_USER=$MYSQL_APP_USER_DEFAULT
  fi
done

MYSQL_APP_USER_PASSWORD=""
MYSQL_APP_USER_PASSWORD_DEFAULT=$(openssl rand -base64 12)

while [ -z "$MYSQL_APP_USER_PASSWORD" ]
do
  echo -n $(PromptDefaultValue "Enter mysql app user password : " $MYSQL_APP_USER_PASSWORD_DEFAULT)
  read MYSQL_APP_USER_PASSWORD

  if [ -z "$MYSQL_APP_USER_PASSWORD" ]; then
    MYSQL_APP_USER_PASSWORD=$MYSQL_APP_USER_PASSWORD_DEFAULT
  fi
done

echo ''

log_action_begin_msg "Check become root with sudo permission"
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

log_action_begin_msg "Install MySQL server software"
sudo DEBIAN_FRONTEND=noninteractive apt-get install -qq -y mysql-server mysql-client > /dev/null 2>&1
log_action_end_msg $?

log_action_begin_msg "Install additional software"
sudo DEBIAN_FRONTEND=noninteractive apt-get install -qq -y zip unzip memcached htop iotop > /dev/null 2>&1
log_action_end_msg $?

log_action_begin_msg "Get value of mysql server memory"
MYSQL_SERVER_MEMORY=$(free -m | awk '/Mem:/{print $2}')
log_action_end_msg $?

log_action_begin_msg "Get value of mysql innodb_buffer_pool_size memory (70%% from server memory)"
MYSQL_BUFFER_MEMORY=$(( (75 * $MYSQL_SERVER_MEMORY / 100) ))
log_action_end_msg $?

FILE="/etc/mysql/mysql.conf.d/tuning.cnf"
log_action_begin_msg "Customize MySQL config with file $FILE"
if [[ -f "$FILE" ]]; then
  log_failure_msg "File $FILE exists already. Skip"
  false
else
  echo "[mysqld]
bind-address                    = 0.0.0.0

default_time_zone               = '+00:00'

#innodb_flush_log_at_trx_commit  = 2
innodb_flush_log_at_trx_commit  = 0

innodb_buffer_pool_size         = "$MYSQL_BUFFER_MEMORY"M

#sql_mode                        = STRICT_TRANS_TABLES,NO_ZERO_IN_DATE,NO_ZERO_DATE,ERROR_FOR_DIVISION_BY_ZERO,NO_ENGINE_SUBSTITUTION

# binlog expire by 7 days (30 days by default)
# binlog_expire_logs_seconds      = 604800
disable_log_bin

max_connections                 = 512

log-error-verbosity             = 1
" | sudo tee $FILE > /dev/null 2>&1
  log_action_end_msg $?
fi

log_action_begin_msg "Create MySQL ``"$MYSQL_APP_DATABASE"`` database"
sudo mysql -uroot <<< "CREATE DATABASE "$MYSQL_APP_DATABASE";"
log_action_end_msg $?

log_action_begin_msg "Create MySQL user "$MYSQL_SUPER_USER"'@'%%'"
sudo mysql -uroot <<< "CREATE USER '"$MYSQL_SUPER_USER"'@'%' IDENTIFIED BY '"$MYSQL_SUPER_USER_PASSWORD"'"
log_action_end_msg $?

log_action_begin_msg "Grant previlages for MySQL user "$MYSQL_SUPER_USER"'@'%%'"
sudo mysql -uroot <<< "GRANT ALL PRIVILEGES ON *.* TO '"$MYSQL_SUPER_USER"'@'%' WITH GRANT OPTION;"
log_action_end_msg $?

log_action_begin_msg "Create MySQL user "$MYSQL_APP_USER"'@'%%'"
sudo mysql -uroot <<< "CREATE USER '"$MYSQL_APP_USER"'@'%' IDENTIFIED BY '"$MYSQL_APP_USER_PASSWORD"';"
log_action_end_msg $?
log_action_begin_msg "Grant previlages for MySQL user "$MYSQL_APP_DATABASE"'@'%%'"
sudo mysql -uroot <<< "GRANT ALL PRIVILEGES ON "$MYSQL_APP_DATABASE".* TO '"$MYSQL_APP_USER"'@'%';"
log_action_end_msg $?

log_action_begin_msg "Flush previlages"
sudo mysql -uroot <<< "FLUSH PRIVILEGES;"
log_action_end_msg $?


log_action_begin_msg "Enable MySQL service"
sudo systemctl enable mysql > /dev/null 2>&1
log_action_end_msg $?

log_action_begin_msg "Restart MySQL service"
sudo systemctl restart mysql
log_action_end_msg $?

echo ''
echo "======================================================================================================="
echo ''
echo "To protect access to mysql server you can setup firewall"
echo ''
echo "1. Install firewall persistent daemons"
echo " "
echo "sudo DEBIAN_FRONTEND=noninteractive apt-get install -y iptables-persistent ipset-persistent netfilter-persistent"
echo "sudo systemctl enable netfilter-persistent"
echo " "

echo "2. Create ipset list"
echo " "
echo "echo '"
echo "create mysqlipset hash:net family inet hashsize 1024 maxelem 65536"
echo "add mysqlipset <webapp_ip_address_1>"
echo "add mysqlipset <webapp_ip_address_2>"
echo "' | tee /etc/iptables/ipsets > /dev/null 2>&1"
echo " "

echo "3. Create iptables rules"
echo " "
echo "echo '"
echo "*filter"
echo ":INPUT ACCEPT [753:282528]"
echo ":FORWARD ACCEPT [0:0]"
echo ":OUTPUT ACCEPT [598:76154]"
echo "-A INPUT -p tcp -s 127.0.0.1/32 -m multiport --dports 3306,33060 -j ACCEPT"
echo "-A INPUT -p tcp -m set --match-set mysqlipset src -m multiport --dports 3306,33060 -j ACCEPT"
echo "-A INPUT -p tcp -m multiport --dports 3306,33060 -j REJECT --reject-with icmp-port-unreachable"
echo "COMMIT"
echo "' | tee /etc/iptables/rules.v4 > /dev/null 2>&1"
echo " "

echo "4. Load ipset list and iptables rules"
echo " "
echo "sudo netfilter-persistent reload"
echo " "

echo "======================================================================================================="
echo ''
echo '~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~'
echo "Do not forger to save credentials:"
echo ''

echo "mysql superuser name: "$MYSQL_SUPER_USER
echo "mysql superuser password: "$MYSQL_SUPER_USER_PASSWORD
echo "mysql app database name: "$MYSQL_APP_DATABASE
echo "mysql app user name: "$MYSQL_APP_USER
echo "mysql app user password: "$MYSQL_APP_USER_PASSWORD
echo ''
echo '~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~'
echo ''
