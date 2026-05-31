#!/bin/bash
set -e

echo "${MYHOSTNAME}" > /etc/mailname

envsubst < /etc/postfix/main.cf.template > /etc/postfix/main.cf

cat > /etc/postfix/sasl_passwd <<EOF
${RELAY_HOST} ${SMTP_USER}:${SMTP_PASS}
EOF

postmap /etc/postfix/sasl_passwd
chmod 600 /etc/postfix/sasl_passwd /etc/postfix/sasl_passwd.db

cat > /etc/postfix/generic <<EOF
root@${MYHOSTNAME} ${SMTP_FROM}
@${MYHOSTNAME} ${SMTP_FROM}
admin@email.com ${SMTP_FROM}
EOF

postmap /etc/postfix/generic

postfix start-fg
