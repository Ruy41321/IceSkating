'use strict';
// Landing pages of the email links. Opening a page changes nothing (mail scanners fetch every
// link): the token is redeemed only when the person presses the button.

(function () {
  const TEXTS = {
    en: {
      verifyIntro: 'Press the button to confirm your email address.',
      verifyButton: 'Confirm email',
      verifyDone: 'Email confirmed. You can now log in from the game.',
      resetIntro: 'Choose a new password (at least 8 characters).',
      newPassword: 'New password',
      confirmPassword: 'Repeat the new password',
      resetButton: 'Set password',
      resetDone: 'Password changed. You can now log in from the game with the new password.',
      mismatch: 'The two passwords do not match.',
      tooShort: 'The password must be at least 8 characters.',
      invalidLink: 'This link is invalid or has expired. Request a new one from the game.',
      missingToken: 'This link is incomplete: open it again from the email.',
      rateLimited: 'Too many attempts, try again later.',
      failed: 'Something went wrong, try again in a moment.',
      working: 'Please wait...',
      terms: 'I am at least 14 years old, I accept the licence agreement (EULA) and I have read the privacy policy.',
      termsRequired: 'To go on, tick the box above.',
      eula: 'Licence agreement (EULA)',
      privacy: 'Privacy policy',
    },
    it: {
      verifyIntro: 'Premi il pulsante per confermare il tuo indirizzo email.',
      verifyButton: 'Conferma email',
      verifyDone: 'Email confermata. Ora puoi accedere dal gioco.',
      resetIntro: 'Scegli una nuova password (almeno 8 caratteri).',
      newPassword: 'Nuova password',
      confirmPassword: 'Ripeti la nuova password',
      resetButton: 'Imposta password',
      resetDone: 'Password cambiata. Ora puoi accedere dal gioco con la nuova password.',
      mismatch: 'Le due password non coincidono.',
      tooShort: 'La password deve avere almeno 8 caratteri.',
      invalidLink: 'Questo link non è valido o è scaduto. Richiedine uno nuovo dal gioco.',
      missingToken: 'Questo link è incompleto: aprilo di nuovo dalla email.',
      rateLimited: 'Troppi tentativi, riprova più tardi.',
      failed: 'Qualcosa è andato storto, riprova tra poco.',
      working: 'Attendere...',
      terms: "Ho almeno 14 anni, accetto il contratto di licenza (EULA) e ho letto l'informativa sulla privacy.",
      termsRequired: 'Per continuare spunta la casella qui sopra.',
      eula: 'Contratto di licenza (EULA)',
      privacy: 'Informativa sulla privacy',
    },
    es: {
      verifyIntro: 'Pulsa el botón para confirmar tu dirección de correo.',
      verifyButton: 'Confirmar correo',
      verifyDone: 'Correo confirmado. Ya puedes iniciar sesión desde el juego.',
      resetIntro: 'Elige una contraseña nueva (al menos 8 caracteres).',
      newPassword: 'Contraseña nueva',
      confirmPassword: 'Repite la contraseña nueva',
      resetButton: 'Guardar contraseña',
      resetDone: 'Contraseña cambiada. Ya puedes iniciar sesión desde el juego con la nueva.',
      mismatch: 'Las dos contraseñas no coinciden.',
      tooShort: 'La contraseña debe tener al menos 8 caracteres.',
      invalidLink: 'Este enlace no es válido o ha caducado. Pide uno nuevo desde el juego.',
      missingToken: 'Este enlace está incompleto: ábrelo de nuevo desde el correo.',
      rateLimited: 'Demasiados intentos, vuelve a probar más tarde.',
      failed: 'Algo ha salido mal, vuelve a probar en un momento.',
      working: 'Espera...',
      terms: 'Tengo al menos 14 años, acepto el contrato de licencia (EULA) y he leído la política de privacidad.',
      termsRequired: 'Para continuar, marca la casilla de arriba.',
      eula: 'Contrato de licencia (EULA)',
      privacy: 'Política de privacidad',
    },
    fr: {
      verifyIntro: 'Appuie sur le bouton pour confirmer ton adresse e-mail.',
      verifyButton: "Confirmer l'e-mail",
      verifyDone: 'E-mail confirmé. Tu peux maintenant te connecter depuis le jeu.',
      resetIntro: 'Choisis un nouveau mot de passe (au moins 8 caractères).',
      newPassword: 'Nouveau mot de passe',
      confirmPassword: 'Répète le nouveau mot de passe',
      resetButton: 'Enregistrer le mot de passe',
      resetDone: 'Mot de passe changé. Tu peux maintenant te connecter depuis le jeu avec le nouveau.',
      mismatch: 'Les deux mots de passe ne correspondent pas.',
      tooShort: 'Le mot de passe doit avoir au moins 8 caractères.',
      invalidLink: "Ce lien n'est pas valide ou a expiré. Demandes-en un nouveau depuis le jeu.",
      missingToken: "Ce lien est incomplet : ouvre-le à nouveau depuis l'e-mail.",
      rateLimited: 'Trop de tentatives, réessaie plus tard.',
      failed: 'Un problème est survenu, réessaie dans un instant.',
      working: 'Patiente...',
      terms: "J'ai au moins 14 ans, j'accepte le contrat de licence (EULA) et j'ai lu la politique de confidentialité.",
      termsRequired: 'Pour continuer, coche la case ci-dessus.',
      eula: 'Contrat de licence (EULA)',
      privacy: 'Politique de confidentialité',
    },
    de: {
      verifyIntro: 'Drücke auf die Schaltfläche, um deine E-Mail-Adresse zu bestätigen.',
      verifyButton: 'E-Mail bestätigen',
      verifyDone: 'E-Mail bestätigt. Du kannst dich jetzt im Spiel anmelden.',
      resetIntro: 'Wähle ein neues Passwort (mindestens 8 Zeichen).',
      newPassword: 'Neues Passwort',
      confirmPassword: 'Neues Passwort wiederholen',
      resetButton: 'Passwort speichern',
      resetDone: 'Passwort geändert. Du kannst dich jetzt im Spiel mit dem neuen Passwort anmelden.',
      mismatch: 'Die beiden Passwörter stimmen nicht überein.',
      tooShort: 'Das Passwort muss mindestens 8 Zeichen lang sein.',
      invalidLink: 'Dieser Link ist ungültig oder abgelaufen. Fordere im Spiel einen neuen an.',
      missingToken: 'Dieser Link ist unvollständig: Öffne ihn noch einmal aus der E-Mail.',
      rateLimited: 'Zu viele Versuche, versuche es später noch einmal.',
      failed: 'Etwas ist schiefgelaufen, versuche es gleich noch einmal.',
      working: 'Bitte warten...',
      terms: 'Ich bin mindestens 14 Jahre alt, akzeptiere den Lizenzvertrag (EULA) und habe die Datenschutzerklärung gelesen.',
      termsRequired: 'Setze oben das Häkchen, um fortzufahren.',
      eula: 'Lizenzvertrag (EULA)',
      privacy: 'Datenschutzerklärung',
    },
    pt_BR: {
      verifyIntro: 'Aperte o botão para confirmar seu endereço de e-mail.',
      verifyButton: 'Confirmar e-mail',
      verifyDone: 'E-mail confirmado. Agora você pode entrar pelo jogo.',
      resetIntro: 'Escolha uma nova senha (pelo menos 8 caracteres).',
      newPassword: 'Nova senha',
      confirmPassword: 'Repita a nova senha',
      resetButton: 'Salvar senha',
      resetDone: 'Senha alterada. Agora você pode entrar pelo jogo com a nova senha.',
      mismatch: 'As duas senhas não são iguais.',
      tooShort: 'A senha deve ter pelo menos 8 caracteres.',
      invalidLink: 'Este link não é válido ou expirou. Peça um novo pelo jogo.',
      missingToken: 'Este link está incompleto: abra-o de novo pelo e-mail.',
      rateLimited: 'Muitas tentativas, tente de novo mais tarde.',
      failed: 'Algo deu errado, tente de novo daqui a pouco.',
      working: 'Aguarde...',
      terms: 'Tenho pelo menos 14 anos, aceito o contrato de licença (EULA) e li a política de privacidade.',
      termsRequired: 'Para continuar, marque a caixa acima.',
      eula: 'Contrato de licença (EULA)',
      privacy: 'Política de privacidade',
    },
  };

  const params = new URLSearchParams(window.location.search);
  const lang = Object.hasOwn(TEXTS, params.get('lang')) ? params.get('lang') : 'en';
  const t = TEXTS[lang];
  const token = params.get('token') || '';
  const page = document.body.dataset.page;
  const button = document.getElementById('submit');
  const status = document.getElementById('status');
  // Shown when the API asks for it: the account was created by a game without the acceptance box.
  const terms = document.getElementById('terms');

  document.documentElement.lang = lang.replace('_', '-');
  document.querySelectorAll('[data-text]').forEach((el) => { el.textContent = t[el.dataset.text]; });
  document.querySelectorAll('[data-placeholder]').forEach((el) => { el.placeholder = t[el.dataset.placeholder]; });

  document.querySelectorAll('#terms a').forEach((el) => { el.href += `?lang=${lang === 'it' ? 'it' : 'en'}`; });

  function show(message, isError) {
    status.textContent = message;
    status.className = isError ? 'error' : '';
  }

  async function post(path, body) {
    button.disabled = true;
    show(t.working, false);
    if (!terms.hidden) body.acceptTerms = document.getElementById('accept').checked;
    try {
      const response = await fetch(path, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) });
      if (response.ok) return true;
      const data = await response.json().catch(() => ({}));
      if (data.code === 'terms_required') terms.hidden = false;
      show(data.code === 'terms_required' ? t.termsRequired : response.status === 429 ? t.rateLimited : data.code === 'invalid_or_expired_token' ? t.invalidLink : t.failed, true);
    } catch {
      show(t.failed, true);
    }
    button.disabled = false;
    return false;
  }

  if (!token) {
    button.disabled = true;
    show(t.missingToken, true);
    return;
  }

  if (page === 'verify') {
    button.addEventListener('click', async () => {
      if (await post('/api/v1/auth/verify-email', { token })) {
        button.hidden = true;
        show(t.verifyDone, false);
      }
    });
  } else {
    const form = document.getElementById('form');
    form.addEventListener('submit', async (event) => {
      event.preventDefault();
      const password = document.getElementById('password').value;
      if (password.length < 8) return show(t.tooShort, true);
      if (password !== document.getElementById('confirm').value) return show(t.mismatch, true);
      if (await post('/api/v1/auth/password-reset/confirm', { token, newPassword: password })) {
        form.hidden = true;
        show(t.resetDone, false);
      }
    });
  }
})();
