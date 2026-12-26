'use strict';
// Outgoing mail: the two link messages (email verification, password reset) and their transports.
// The raw token only exists inside the link built here; it is never returned by any route.

const nodemailer = require('nodemailer');
const log = require('./log');

// Same languages as the game (LocalizationManager) and public/auth.js; anything else gets English.
const TEXTS = {
  en: {
    verifySubject: 'Confirm your Ice Skating account',
    verifyBody: (username, link, hours) =>
      `Hi ${username},\n\nconfirm your email address to activate your Ice Skating account:\n\n${link}\n\n` +
      `The link expires in ${hours} hours. If you did not create this account, ignore this message.\n`,
    resetSubject: 'Reset your Ice Skating password',
    resetBody: (username, link, minutes) =>
      `Hi ${username},\n\nsomeone asked to reset the password of your Ice Skating account. ` +
      `To choose a new password open:\n\n${link}\n\nThe link expires in ${minutes} minutes and works once. ` +
      `If you did not ask for it, ignore this message: your password does not change.\n`,
  },
  it: {
    verifySubject: 'Conferma il tuo account Ice Skating',
    verifyBody: (username, link, hours) =>
      `Ciao ${username},\n\nconferma il tuo indirizzo email per attivare il tuo account Ice Skating:\n\n${link}\n\n` +
      `Il link scade tra ${hours} ore. Se non hai creato tu questo account, ignora questo messaggio.\n`,
    resetSubject: 'Reimposta la password di Ice Skating',
    resetBody: (username, link, minutes) =>
      `Ciao ${username},\n\nè stato chiesto di reimpostare la password del tuo account Ice Skating. ` +
      `Per sceglierne una nuova apri:\n\n${link}\n\nIl link scade tra ${minutes} minuti e funziona una sola volta. ` +
      `Se non l'hai chiesto tu, ignora questo messaggio: la password non cambia.\n`,
  },
  es: {
    verifySubject: 'Confirma tu cuenta de Ice Skating',
    verifyBody: (username, link, hours) =>
      `Hola, ${username}:\n\nconfirma tu dirección de correo para activar tu cuenta de Ice Skating:\n\n${link}\n\n` +
      `El enlace caduca en ${hours} horas. Si no has creado esta cuenta, ignora este mensaje.\n`,
    resetSubject: 'Restablece tu contraseña de Ice Skating',
    resetBody: (username, link, minutes) =>
      `Hola, ${username}:\n\nalguien ha pedido restablecer la contraseña de tu cuenta de Ice Skating. ` +
      `Para elegir una nueva, abre:\n\n${link}\n\nEl enlace caduca en ${minutes} minutos y funciona una sola vez. ` +
      `Si no lo has pedido tú, ignora este mensaje: tu contraseña no cambia.\n`,
  },
  fr: {
    verifySubject: 'Confirme ton compte Ice Skating',
    verifyBody: (username, link, hours) =>
      `Bonjour ${username},\n\nconfirme ton adresse e-mail pour activer ton compte Ice Skating :\n\n${link}\n\n` +
      `Le lien expire dans ${hours} heures. Si tu n'as pas créé ce compte, ignore ce message.\n`,
    resetSubject: 'Réinitialise ton mot de passe Ice Skating',
    resetBody: (username, link, minutes) =>
      `Bonjour ${username},\n\nquelqu'un a demandé à réinitialiser le mot de passe de ton compte Ice Skating. ` +
      `Pour en choisir un nouveau, ouvre :\n\n${link}\n\nLe lien expire dans ${minutes} minutes et ne fonctionne qu'une fois. ` +
      `Si ce n'est pas toi, ignore ce message : ton mot de passe ne change pas.\n`,
  },
  de: {
    verifySubject: 'Bestätige dein Ice-Skating-Konto',
    verifyBody: (username, link, hours) =>
      `Hallo ${username},\n\nbestätige deine E-Mail-Adresse, um dein Ice-Skating-Konto zu aktivieren:\n\n${link}\n\n` +
      `Der Link läuft in ${hours} Stunden ab. Wenn du dieses Konto nicht erstellt hast, ignoriere diese Nachricht.\n`,
    resetSubject: 'Setze dein Ice-Skating-Passwort zurück',
    resetBody: (username, link, minutes) =>
      `Hallo ${username},\n\njemand möchte das Passwort deines Ice-Skating-Kontos zurücksetzen. ` +
      `Um ein neues zu wählen, öffne:\n\n${link}\n\nDer Link läuft in ${minutes} Minuten ab und funktioniert nur einmal. ` +
      `Wenn du das nicht warst, ignoriere diese Nachricht: Dein Passwort bleibt unverändert.\n`,
  },
  pt_BR: {
    verifySubject: 'Confirme sua conta do Ice Skating',
    verifyBody: (username, link, hours) =>
      `Olá, ${username}!\n\nConfirme seu endereço de e-mail para ativar sua conta do Ice Skating:\n\n${link}\n\n` +
      `O link expira em ${hours} horas. Se você não criou esta conta, ignore esta mensagem.\n`,
    resetSubject: 'Redefina sua senha do Ice Skating',
    resetBody: (username, link, minutes) =>
      `Olá, ${username}!\n\nAlguém pediu para redefinir a senha da sua conta do Ice Skating. ` +
      `Para escolher uma nova, abra:\n\n${link}\n\nO link expira em ${minutes} minutos e funciona uma única vez. ` +
      `Se não foi você, ignore esta mensagem: sua senha não muda.\n`,
  },
};

function language(lang) {
  return typeof lang === 'string' && Object.hasOwn(TEXTS, lang) ? lang : 'en';
}

function createMailer(config) {
  const mail = config.mail;
  let transport = null;
  if (mail.transport === 'smtp') {
    transport = nodemailer.createTransport({
      host: mail.host,
      port: mail.port,
      secure: mail.security === 'tls', // implicit TLS (port 465)
      requireTLS: mail.security === 'starttls', // refuse a relay that does not offer STARTTLS
      ignoreTLS: mail.security === 'none',
      auth: mail.username ? { user: mail.username, pass: mail.password } : undefined,
      connectionTimeout: mail.timeoutSeconds * 1000,
      greetingTimeout: mail.timeoutSeconds * 1000,
      socketTimeout: mail.timeoutSeconds * 1000,
      // The relay's certificate is always verified: there is deliberately no switch to disable it.
    });
  }

  async function send(to, subject, text) {
    if (!transport) {
      // MAIL_TRANSPORT=log: development only (enforced by config validation).
      log.info('Mail (log transport)', { to, subject, text });
      return;
    }
    await transport.sendMail({ from: { name: mail.fromName, address: mail.fromAddress }, to, subject, text });
  }

  function link(pathname, token, lang) {
    const url = new URL(pathname, config.publicBaseUrl);
    url.searchParams.set('token', token);
    url.searchParams.set('lang', language(lang));
    return url.toString();
  }

  return {
    async sendVerification(user, token, lang) {
      const t = TEXTS[language(lang)];
      await send(user.email, t.verifySubject, t.verifyBody(user.username, link('/verify-email', token, lang), config.verifyEmailTtlHours));
    },
    async sendPasswordReset(user, token, lang) {
      const t = TEXTS[language(lang)];
      await send(user.email, t.resetSubject, t.resetBody(user.username, link('/password-reset', token, lang), config.passwordResetTtlMinutes));
    },
  };
}

module.exports = { createMailer };
