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
  echo -n "Get server domain name. WARNING: domain.com should be created already : "
  read NGINX_DOMAIN
done

NGINX_AUTH_USER=""
NGINX_AUTH_USER_DEFAULT="mod"

while [ -z "$NGINX_AUTH_USER" ]
do
  echo -n $(PromptDefaultValue "Enter nginx auth username" $NGINX_AUTH_USER_DEFAULT)
  read NGINX_AUTH_USER

  if [ -z "$NGINX_AUTH_USER" ]; then
    NGINX_AUTH_USER=$NGINX_AUTH_USER_DEFAULT
  fi
done

NGINX_AUTH_PASSWORD=""
NGINX_AUTH_PASSWORD_DEFAULT="dom"

while [ -z "$NGINX_AUTH_PASSWORD" ]
do
  echo -n $(PromptDefaultValue "Enter nginx auth username" $NGINX_AUTH_PASSWORD_DEFAULT)
  read NGINX_AUTH_PASSWORD

  if [ -z "$NGINX_AUTH_PASSWORD" ]; then
    NGINX_AUTH_PASSWORD=$NGINX_AUTH_PASSWORD_DEFAULT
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

sudo timedatectl set-timezone Etc/UTC --no-ask-password

log_action_begin_msg "Update list of available packages"
sudo DEBIAN_FRONTEND=noninteractive apt-get update -qq
log_action_end_msg $?

log_action_begin_msg "Upgrade the system by installing/upgrading packages"
sudo DEBIAN_FRONTEND=noninteractive apt-get upgrade -qq -y > /dev/null 2>&1
log_action_end_msg $?


log_action_begin_msg "Install nginx server software"
sudo DEBIAN_FRONTEND=noninteractive apt-get install -qq -y nginx > /dev/null 2>&1
log_action_end_msg $?

log_action_begin_msg "Install additional software"
sudo DEBIAN_FRONTEND=noninteractive apt-get install -qq -y zip unzip htop iotop git curl cron > /dev/null 2>&1
log_action_end_msg $?


# Populate www-data user with bash configs

log_action_begin_msg "Create nginx webserver dirs /var/www/$NGINX_DOMAIN/log and /var/www/$NGINX_DOMAIN/html"
sudo mkdir -p /var/www/$NGINX_DOMAIN/log /var/www/$NGINX_DOMAIN/html
log_action_end_msg $?

log_action_begin_msg "Enable rotating nginx logs /var/www/$NGINX_DOMAIN/log "
sudo sed -i '1i/var/www/'$NGINX_DOMAIN'/log/*.log' /etc/logrotate.d/nginx
log_action_end_msg $?

log_action_begin_msg "Copy skel template to /var/www/"
sudo cp /etc/skel/.bash_logout /var/www/ && sudo cp /etc/skel/.bashrc /var/www/ && sudo cp /etc/skel/.profile /var/www/
log_action_end_msg $?

log_action_begin_msg "Set www-data as owner of /var/www/"
sudo chown -R www-data: /var/www
log_action_end_msg $?

log_action_begin_msg "Enable bash for www-data user"
sudo usermod -s /bin/bash www-data
log_action_end_msg $?

#info "Setup Claudflare IP Address helpers"

log_action_begin_msg "Download Claudflare IP Address nginx helpers"
cd /opt && sudo git clone https://github.com/exploitfate/cfip.git > /dev/null 2>&1
FILE="/opt/cfip/update.sh"
sudo chmod +x $FILE
log_action_end_msg $?

log_action_begin_msg "Run Claudflare IP Address nginx helpers to generate config"
sudo $FILE
log_action_end_msg $?

FILE="/etc/cron.d/cfip"
log_action_begin_msg "Create cron task $FILE to update Claudflare IP Address nginx helpers"
if [[ -f "$FILE" ]]; then
  log_failure_msg "File $FILE exists already. Skip"
  false
else
  echo '
# /etc/cron.d/cfip: crontab entries to update Cloudflare IPs for nginx config
SHELL=/bin/bash
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin:/usr/games:/usr/local/games:/snap/bin

0 0 * * * /opt/cfip/update.sh
' | sudo tee $FILE > /dev/null 2>&1
fi
log_action_end_msg $?

FILE="/etc/nginx/conf.d/charset.conf"
log_action_begin_msg "Create $FILE helper"
if [[ -f "$FILE" ]]; then
  log_failure_msg "File $FILE exists already. Skip"
  false
else
  echo '
#Specify a charset
charset utf-8;

#server_tokens off;

merge_slashes off;

' | sudo tee $FILE > /dev/null 2>&1
fi
log_action_end_msg $?

FILE="/etc/nginx/conf.d/buffers.conf"
log_action_begin_msg "Create $FILE helper"
if [[ -f "$FILE" ]]; then
  log_failure_msg "File $FILE exists already. Skip"
  false
else
  echo '
proxy_buffers 16 1024k;
proxy_buffer_size 1024k;
fastcgi_buffers 16 1024k;
fastcgi_buffer_size 1024k;
client_body_buffer_size     128M;
client_max_body_size        128M;

' | sudo tee $FILE > /dev/null 2>&1
fi
log_action_end_msg $?

FILE="/etc/nginx/conf.d/gzip.conf"
log_action_begin_msg "Create $FILE helper"
if [[ -f "$FILE" ]]; then
  log_failure_msg "File $FILE exists already. Skip"
  false
else
  echo '
# Gzip Settings
#gzip on;               # enabled by default
#gzip_disable "msie6";  # enabled by default
gzip_vary on;
gzip_proxied any;
gzip_comp_level 6;
gzip_buffers 16 8k;
gzip_types
    application/atom+xml
    application/javascript
    application/x-javascript
    application/json
    application/ld+json
    application/manifest+json
    application/rss+xml
    application/vnd.geo+json
    application/vnd.ms-fontobject
    application/x-font-ttf
    application/x-web-app-manifest+json
    application/xhtml+xml
    application/xml
    font/opentype
    image/bmp
    image/svg+xml
    image/x-icon
    text/cache-manifest
    text/css
    text/plain
    text/vcard
    text/vnd.rim.location.xloc
    text/vtt
    text/x-component
    text/x-cross-domain-policy;

' | sudo tee $FILE > /dev/null 2>&1
fi
log_action_end_msg $?

FILE="/etc/nginx/conf.d/names_hash.conf"
log_action_begin_msg "Create $FILE helper"
if [[ -f "$FILE" ]]; then
  log_failure_msg "File $FILE exists already. Skip"
  false
else
  echo '
server_names_hash_max_size 1024;
#server_names_hash_bucket_size 128;

' | sudo tee $FILE > /dev/null 2>&1
fi
log_action_end_msg $?

FILE="/etc/nginx/cross-domain-fonts.conf"
log_action_begin_msg "Create $FILE helper"
if [[ -f "$FILE" ]]; then
  log_failure_msg "File $FILE exists already. Skip"
  false
else
  echo '
# Cross domain webfont access
location ~* \.(?:ttf|ttc|otf|eot|woff|woff2)$ {
    # Also, set cache rules for webfonts.
    #
    # See http://wiki.nginx.org/HttpCoreModule#location
    # And https://github.com/h5bp/server-configs/issues/85
    # And https://github.com/h5bp/server-configs/issues/86
    expires 1M;
    access_log off;
    add_header Cache-Control "public";
}
' | sudo tee $FILE > /dev/null 2>&1
fi
log_action_end_msg $?


FILE="/etc/nginx/expires.conf"
log_action_begin_msg "Create $FILE helper"
if [[ -f "$FILE" ]]; then
  log_failure_msg "File $FILE exists already. Skip"
  false
else
  echo '
# Expire rules for static content

# No default expire rule. This config mirrors that of apache as outlined in the
# html5-boilerplate .htaccess file. However, nginx applies rules by location,
# the apache rules are defined by type. A consequence of this difference is that
# if you use no file extension in the url and serve html, with apache you get an
# expire time of 0s, with nginx you would get an expire header of one month in the
# future (if the default expire rule is 1 month). Therefore, do not use a
# default expire rule with nginx unless your site is completely static

# cache.appcache, your document html and data
location ~* \.(?:manifest|appcache|html?|xml|json)$ {
  expires -1;
  #access_log logs/static.log;
}

# Feed
location ~* \.(?:rss|atom)$ {
  expires 1h;
  add_header Cache-Control "public";
}

# Media: images, icons, video, audio, HTC
location ~* \.(?:jpg|jpeg|gif|png|ico|cur|gz|svg|svgz|mp4|ogg|ogv|webm|htc|webp|mp3)$ {
  expires 1M;
  access_log off;
  add_header Cache-Control "public";
}

# CSS and Javascript
location ~* \.(?:css|js)$ {
  expires 1y;
  access_log off;
  add_header Cache-Control "public";
}
# favicon disable logs
location = /favicon.ico {
  access_log off;
  log_not_found off;
}
' | sudo tee $FILE > /dev/null 2>&1
fi
log_action_end_msg $?

FILE="/etc/nginx/protect-system-files.conf"
log_action_begin_msg "Create $FILE helper"
if [[ -f "$FILE" ]]; then
  log_failure_msg "File $FILE exists already. Skip"
  false
else
  echo '
# Prevent clients from accessing hidden files (starting with a dot)
# This is particularly important if you store .htpasswd files in the site hierarchy

# Let’s Encrypt validation requests
location ~ /.well-known {
    allow all;
}

# Prevent clients from accessing to backup/config/source files
location ~* (?:\.(?:bak|config|sql|fla|psd|ini|log|sh|inc|swp|dist|md)|~)$ {
    deny all;
}

# Prevent clients from accessing to backup/config/source files
location ~* (?:\.(?:bak|config|sql|fla|psd|ini|log|sh|inc|swp|dist|md)|~)$ {
    deny all;
}
' | sudo tee $FILE > /dev/null 2>&1
fi
log_action_end_msg $?

FILE="/etc/nginx/noauth.conf"
log_action_begin_msg "Create $FILE helper"
if [[ -f "$FILE" ]]; then
  log_failure_msg "File $FILE exists already. Skip"
  false
else
  echo '
location /.well-known {
        auth_basic off;
        try_files $uri $uri/;
}
location /webhook {
        auth_basic off;
        try_files $uri /$bootstrap$is_args$args;
}

' | sudo tee $FILE > /dev/null 2>&1
fi
log_action_end_msg $?

FILE="/etc/nginx/passwords"
log_action_begin_msg "Create nginx auth_basic password file $FILE helper"
if [[ -f "$FILE" ]]; then
  log_failure_msg "File $FILE exists already. Skip"
  false
else
  printf "${NGINX_AUTH_USER}:$(openssl passwd -apr1 ${NGINX_AUTH_PASSWORD})\n" | sudo tee $FILE > /dev/null 2>&1
fi
log_action_end_msg $?

FILE="/etc/nginx/php-fpm-bootstrap.conf"
log_action_begin_msg "Create nginx php-fpm file $FILE handler"
if [[ -f "$FILE" ]]; then
  log_failure_msg "File $FILE exists already. Skip"
  false
else
  echo '
set           $bootstrap  index.php;
index         $bootstrap;

location / {
        proxy_set_header Host $host;
        add_header Access-Control-Allow-Methods "GET, POST, PUT, DELETE, OPTIONS";
        add_header Access-Control-Allow-Origin $http_origin;
        add_header Access-Control-Allow-Headers "Authorization, Content-Type";
        add_header Access-Control-Allow-Credentials true;
        if ($request_method = OPTIONS) {
                add_header Content-Length 0;
                add_header Content-Type text/plain;
                add_header Access-Control-Allow-Methods "GET, POST, PUT, DELETE, OPTIONS";
                add_header Access-Control-Allow-Origin $http_origin;
                add_header Access-Control-Allow-Headers "Authorization, Content-Type";
                add_header Access-Control-Allow-Credentials true;
                return 200;
        }
        try_files $uri $uri/ /$bootstrap$is_args$args;
}
location ~ \.php$ {
        try_files $uri =404;

        fastcgi_split_path_info ^(.+\.php)(/.+)$;
        fastcgi_index               $bootstrap;

        fastcgi_pass unix:/var/run/php/php-fpm.sock;

        fastcgi_connect_timeout     30s;
        fastcgi_read_timeout        30s;
        fastcgi_send_timeout        60s;
        fastcgi_ignore_client_abort on;
        fastcgi_pass_header         "X-Accel-Expires";

        fastcgi_param  SCRIPT_FILENAME  $document_root$fastcgi_script_name;
        fastcgi_param  PATH_INFO        $fastcgi_path_info;
        fastcgi_param  HTTP_REFERER     $http_referer;
        include fastcgi_params;
}
' | sudo tee $FILE > /dev/null 2>&1
fi
log_action_end_msg $?


FILE="/etc/nginx/sites-available/$NGINX_DOMAIN-http.conf"
log_action_begin_msg "Create http server name config $FILE"
if [[ -f "$FILE" ]]; then
  log_failure_msg "File $FILE exists already. Skip"
  false
else
  echo '
# HTTP

server {
        server_name '$NGINX_DOMAIN';
        listen 80;

        root          /var/www/'$NGINX_DOMAIN'/html;

        # auth_basic "Protected";
        # auth_basic_user_file passwords;
        # include noauth.conf;

        access_log    /var/www/'$NGINX_DOMAIN'/log/access.log combined buffer=16k;
        error_log     /var/www/'$NGINX_DOMAIN'/log/error.log notice;

        # Remove all double or triple slashes
        rewrite ^(.*)//+(.*)$ $1/$2 permanent;

        # Avoid index.php in URI
        if ($request_uri ~* "^(.*/)index\.php(?:.*)$") {
            return 301 $1$is_args$args;
        }


        include cross-domain-fonts.conf;
        include protect-system-files.conf;
        include expires.conf;


        include php-fpm-bootstrap.conf;
}

# Redirects

# http://www.domain.com => http://domain.com
#server {
#        server_name www.'$NGINX_DOMAIN';
#        listen 80;
#
#        return 301 http://'$NGINX_DOMAIN'$request_uri;
#}

# http://omain.com => https://domain.com
#server {
#        server_name '$NGINX_DOMAIN';
#        listen 80;
#
#        return 301 http://'$NGINX_DOMAIN'$request_uri;
#}

' | sudo tee $FILE > /dev/null 2>&1
fi
log_action_end_msg $?

FILE="/etc/nginx/sites-available/$NGINX_DOMAIN-https.conf"
log_action_begin_msg "Create https server name config $FILE"
if [[ -f "$FILE" ]]; then
  log_failure_msg "File $FILE exists already. Skip"
  false
else
  echo '
# HTTPS
server {
        server_name '$NGINX_DOMAIN';
        listen 443 ssl;
        http2 on;

        ssl_certificate /etc/letsencrypt/live/'$NGINX_DOMAIN'/fullchain.pem;
        ssl_certificate_key /etc/letsencrypt/live/'$NGINX_DOMAIN'/privkey.pem;

        ssl_dhparam /etc/nginx/ssldhparam/'$NGINX_DOMAIN'/dhparam.pem;

        # Let’s Encrypt certificates no longer include OCSP URLs, so OCSP stapling is not used
        # resolver 8.8.8.8 8.8.4.4;
        # ssl_stapling on;
        # ssl_stapling_verify on;

        root          /var/www/'$NGINX_DOMAIN'/html;

        # auth_basic "Protected";
        # auth_basic_user_file passwords;
        # include noauth.conf;


        access_log    /var/www/'$NGINX_DOMAIN'/log/access.log combined buffer=16k;
        error_log     /var/www/'$NGINX_DOMAIN'/log/error.log notice;

        # Remove all double or triple slashes
        rewrite ^(.*)//+(.*)$ $1/$2 permanent;

        # Avoid index.php in URI
        if ($request_uri ~* "^(.*/)index\.php(?:.*)$") {
            return 301 $1$is_args$args;
        }


        include cross-domain-fonts.conf;
        include protect-system-files.conf;
        include expires.conf;


        include php-fpm-bootstrap.conf;
}

# Redirects

# https://www.domain.com => https://domain.com
#server {
#        server_name www.'$NGINX_DOMAIN';
#        listen 443 ssl;
#        http2 on;

#        ssl_certificate /etc/letsencrypt/live/'$NGINX_DOMAIN'/fullchain.pem;
#        ssl_certificate_key /etc/letsencrypt/live/'$NGINX_DOMAIN'/privkey.pem;
#
#        return 301 https://'$NGINX_DOMAIN'$request_uri;
#}

' | sudo tee $FILE > /dev/null 2>&1
fi
log_action_end_msg $?

log_action_begin_msg "Enable http $NGINX_DOMAIN config"
cd /etc/nginx/sites-enabled/
sudo ln -s ../sites-available/$NGINX_DOMAIN-http.conf .
log_action_end_msg $?

log_action_begin_msg "Reload nginx config"
sudo nginx -t && sudo service nginx restart > /dev/null 2>&1
log_action_end_msg $?


log_action_begin_msg "Install certbot"
sudo DEBIAN_FRONTEND=noninteractive apt-get install -qq -y certbot python3-certbot-nginx > /dev/null 2>&1
log_action_end_msg $?

log_action_begin_msg "Request certbot certificate for domains: $NGINX_DOMAIN"
sudo certbot certonly --dry-run --nginx --agree-tos --no-eff-email --email admin@$NGINX_DOMAIN -d $NGINX_DOMAIN && sudo certbot certonly --nginx --agree-tos --no-eff-email --email admin@$NGINX_DOMAIN -d $NGINX_DOMAIN > /dev/null 2>&1
log_action_end_msg $?

FILE="/etc/letsencrypt/renewal-hooks/deploy/nginx.sh"
log_action_begin_msg "Create letsencrypt deploy hooks $FILE"
if [[ -f "$FILE" ]]; then
  log_failure_msg "File $FILE exists already. Skip"
  false
else
  echo '#!/bin/bash

systemctl reload nginx
' | sudo tee $FILE > /dev/null 2>&1
  sudo chmod +x $FILE
fi
log_action_end_msg $?

FILE="/etc/nginx/ssldhparam/$NGINX_DOMAIN/dhparam.pem"
log_failure_msg "Generate Diffie-Hellman parameters"
sudo mkdir -p /etc/nginx/ssldhparam/$NGINX_DOMAIN
sudo openssl dhparam -out $FILE 2048 > /dev/null 2>&1
log_action_end_msg $?

log_failure_msg "Enable https $NGINX_DOMAIN config"
cd /etc/nginx/sites-enabled/
sudo ln -s ../sites-available/$NGINX_DOMAIN-https.conf .
log_action_end_msg $?

log_action_begin_msg "Reload nginx config"
sudo nginx -t && sudo service nginx restart > /dev/null 2>&1
log_action_end_msg $?

