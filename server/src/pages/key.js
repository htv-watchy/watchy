// The one script for the key.zuxi.me pages. Plain browser JavaScript, no build step.
// Uses @simplewebauthn/browser from /assets/simplewebauthn.js (window.SimpleWebAuthnBrowser).
// Data from the API is only ever put on the page with textContent.
(function () {
  "use strict";

  var W = window.SimpleWebAuthnBrowser;
  var body = document.body;
  var page = body.dataset.page;
  var $ = function (id) { return document.getElementById(id); };

  var NETWORK = "Can't reach Watchy. Check your connection and try again.";
  var GENERIC = "Something went wrong. Try again.";
  var WAITING = "Waiting for your passkey…";
  var SIGNIN_FAILED = "Passkey sign-in was cancelled or didn't work. Try again or use your password.";
  var DUPLICATE = "This device already has a passkey for Watchy.";
  var OFFER_DAYS = 30;
  var PLATFORMS = {
    web: "Web browser", macos: "macOS", windows: "Windows", linux: "Linux", ios: "iOS",
    android: "Android", androidtv: "Android TV", tizen: "Samsung TV"
  };
  var supported = !!(W && W.browserSupportsWebAuthn());

  function api(method, path, data, headers) {
    var init = { method: method, credentials: "same-origin", headers: headers || {} };
    if (data !== undefined) {
      if (typeof data === "string") {
        init.headers["content-type"] = "application/x-www-form-urlencoded";
        init.body = data;
      } else {
        init.headers["content-type"] = "application/json";
        init.body = JSON.stringify(data);
      }
    }
    return fetch(path, init).then(function (res) {
      if (res.status === 204) return { ok: true, status: 204, data: null };
      return res.json().catch(function () { return {}; }).then(function (json) {
        return { ok: res.ok, status: res.status, data: json };
      });
    }, function () {
      return { ok: false, status: 0, data: { error: NETWORK } };
    });
  }

  var messageOf = function (r) { return (r.data && r.data.error) || GENERIC; };

  function say(el, text) { if (el) el.textContent = text || ""; }

  function done(el, text) {
    if (!el) return;
    el.textContent = text || "";
    el.classList.toggle("done", !!text);
  }

  function busy(button, on) {
    if (!button) return;
    button.disabled = on;
    button.setAttribute("aria-busy", on ? "true" : "false");
  }

  function disableAll(root, on) {
    var els = root.querySelectorAll("button, input");
    for (var i = 0; i < els.length; i++) els[i].disabled = on;
  }

  function show(id) {
    var views = document.querySelectorAll(".column > .stack");
    for (var i = 0; i < views.length; i++) views[i].hidden = views[i].id !== id;
    var h = $(id).querySelector("h1");
    if (h) { h.setAttribute("tabindex", "-1"); h.focus(); }
  }

  function invalid(input, on) {
    if (on) input.setAttribute("aria-invalid", "true");
    else input.removeAttribute("aria-invalid");
  }

  function toLogin() {
    location.assign("/login?next=" + encodeURIComponent(location.pathname + location.search));
  }

  /** "now", "2 hours ago", "today", "yesterday", "3 days ago", then "3 Nov 2026". */
  function when(iso, dayOnly) {
    if (!iso) return "";
    var t = new Date(iso), now = new Date();
    var mins = Math.floor((now - t) / 60000);
    var startOf = function (d) { return new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime(); };
    var days = Math.round((startOf(now) - startOf(t)) / 86400000);
    if (!dayOnly && mins < 1) return "now";
    if (!dayOnly && mins < 60) return mins === 1 ? "1 minute ago" : mins + " minutes ago";
    if (!dayOnly && mins < 12 * 60) return Math.floor(mins / 60) === 1 ? "1 hour ago" : Math.floor(mins / 60) + " hours ago";
    if (days <= 0) return "today";
    if (days === 1) return "yesterday";
    if (days < 7) return days + " days ago";
    return t.toLocaleDateString("en-GB", { day: "numeric", month: "short", year: "numeric" });
  }

  function ceremonyName(e) { return e && (e.name || (e.cause && e.cause.name)); }

  function addPasskey(failed) {
    return api("POST", "/api/passkey/register/options", {}).then(function (r) {
      if (!r.ok) throw { message: messageOf(r), status: r.status };
      return W.startRegistration({ optionsJSON: r.data }).then(function (credential) {
        return api("POST", "/api/passkey/register/verify", { credential: credential });
      }, function (e) {
        var dup = ceremonyName(e) === "InvalidStateError" || (e && e.code === "ERROR_AUTHENTICATOR_PREVIOUSLY_REGISTERED");
        throw { message: dup ? DUPLICATE : failed };
      });
    }).then(function (r) {
      if (!r.ok) throw { message: messageOf(r), status: r.status };
      return r.data;
    });
  }

  function passkeySignIn(autofill) {
    return api("POST", "/api/passkey/options", {}).then(function (r) {
      if (!r.ok) throw { message: messageOf(r) };
      return W.startAuthentication({ optionsJSON: r.data, useBrowserAutofill: autofill }).catch(function () {
        throw { message: SIGNIN_FAILED };
      });
    }).then(function (credential) {
      return api("POST", "/api/passkey/verify", { credential: credential });
    }).then(function (r) {
      if (!r.ok) throw { message: messageOf(r) };
      return r.data;
    });
  }

  // ---- /login and /authorize (signed out) --------------------------------------------
  function initLogin() {
    var next = body.dataset.next || "/account";
    var go = function () { location.assign(next); };
    var signin = $("signin");
    var passkey = $("passkey");
    var hint = $("passkey-hint");
    var hintText = hint.textContent;
    var pkErr = $("passkey-error");
    var err = $("error");
    var form = $("password-form");
    var u = form.username, p = form.password;
    if (next !== "/account") {
      $("signup-link").href = "/signup?next=" + encodeURIComponent(next);
      $("recover-link").href = "/recover?next=" + encodeURIComponent(next);
    }

    passkey.addEventListener("click", function () {
      say(pkErr, "");
      say(err, "");
      if (!supported) return say(pkErr, "This browser can't use passkeys. Sign in with your password instead.");
      disableAll(signin, true);
      passkey.setAttribute("aria-busy", "true");
      say(hint, WAITING);
      passkeySignIn(false).then(go, function (e) {
        disableAll(signin, false);
        passkey.setAttribute("aria-busy", "false");
        say(hint, hintText);
        say(pkErr, e && typeof e.message === "string" && e.message ? e.message : SIGNIN_FAILED);
        passkey.focus();
      });
    });

    // Offer saved passkeys in the username field's autofill (conditional UI).
    if (supported && W.browserSupportsWebAuthnAutofill) {
      W.browserSupportsWebAuthnAutofill().then(function (ok) {
        if (ok) passkeySignIn(true).then(go, function () {});
      });
    }

    var clear = function () { say(err, ""); invalid(u, false); invalid(p, false); };
    u.addEventListener("input", clear);
    p.addEventListener("input", clear);

    form.addEventListener("submit", function (ev) {
      ev.preventDefault();
      clear();
      say(pkErr, "");
      if (!u.value.trim() || !p.value) {
        invalid(u, !u.value.trim());
        invalid(p, !p.value);
        say(err, "Enter your username and password.");
        (u.value.trim() ? p : u).focus();
        return;
      }
      var button = form.querySelector("button[type=submit]");
      busy(button, true);
      api("POST", "/api/password", { username: u.value.trim(), password: p.value }).then(function (r) {
        if (!r.ok) {
          busy(button, false);
          if (r.status === 401) { invalid(u, true); invalid(p, true); }
          say(err, messageOf(r));
          p.value = "";
          u.focus();
          return;
        }
        offerPasskey(r.data.username);
      });
    });

    // Once after a password sign-in: offer a passkey, unless this device said "Not now" lately.
    function offerPasskey(username) {
      var key = "watchy.passkey-offer." + username;
      var last = 0;
      try { last = Number(localStorage.getItem(key)) || 0; } catch (e) { /* private mode */ }
      if (!supported || Date.now() - last < OFFER_DAYS * 86400000) return go();
      api("GET", "/api/passkeys").then(function (r) {
        if (!r.ok || r.data.length) return go();
        say($("offer-user"), "Signed in as " + username);
        show("offer");
        $("offer-skip").addEventListener("click", function () {
          try { localStorage.setItem(key, String(Date.now())); } catch (e) { /* ignore */ }
          go();
        });
        $("offer-add").addEventListener("click", function () {
          var b = $("offer-add");
          busy(b, true);
          say($("offer-error"), "");
          addPasskey("Creating the passkey was cancelled or didn't work. Try again.").then(go, function (e) {
            busy(b, false);
            say($("offer-error"), e.message);
          });
        });
      });
    }
  }

  // ---- /authorize (signed in): "Signing you in…" after Continue ---------------------------
  function initAuthorize() {
    var form = $("authorize-form");
    form.addEventListener("submit", function (ev) {
      var cont = ev.submitter && ev.submitter.value === "continue";
      if (cont) say($("authorize-status"), "Signing you in…");
      // After the browser has read the form, so the pressed button's value is still sent.
      setTimeout(function () { disableAll(form, true); }, 0);
    });
    window.addEventListener("pageshow", function (ev) {
      if (ev.persisted) { disableAll(form, false); say($("authorize-status"), ""); }
    });
  }

  // ---- /link: approve a TV --------------------------------------------------------------
  function initLink() {
    var err = $("error");
    var form = $("code-form");
    var input = $("code");
    var code = "";
    var norm = function (s) { return s.toUpperCase().replace(/[^A-Z0-9]/g, ""); };

    input.addEventListener("input", function () {
      var start = input.selectionStart, end = input.selectionEnd;
      input.value = input.value.toUpperCase();
      try { input.setSelectionRange(start, end); } catch (e) { /* ignore */ }
      say(err, "");
      invalid(input, false);
    });

    function lookup() {
      say(err, "");
      code = norm(input.value);
      invalid(input, false);
      if (code.length !== 8) {
        invalid(input, true);
        say(err, "Enter the 8-character code from your TV.");
        input.focus();
        return;
      }
      var button = form.querySelector("button[type=submit]");
      busy(button, true);
      api("GET", "/api/device/lookup?user_code=" + encodeURIComponent(code)).then(function (r) {
        busy(button, false);
        if (r.status === 401) return toLogin();
        if (!r.ok) {
          invalid(input, true);
          say(err, messageOf(r));
          input.focus();
          return;
        }
        var platform = PLATFORMS[r.data.platform] || r.data.platform;
        say($("approve-title"), "Approve sign-in on " + r.data.name + " (" + platform + ")?");
        say($("approve-name"), r.data.name);
        say($("approve-platform"), platform);
        say($("approve-code"), code.slice(0, 4) + "-" + code.slice(4));
        show("approve");
      });
    }

    function decide(approve) {
      say($("approve-error"), "");
      var a = $("approve-btn"), d = $("deny");
      busy(a, true);
      busy(d, true);
      api("POST", "/api/device/approve", { user_code: code, approve: approve }).then(function (r) {
        if (r.status === 401) return toLogin();
        if (!r.ok) {
          busy(a, false);
          busy(d, false);
          say($("approve-error"), messageOf(r));
          return;
        }
        $("done-tile").hidden = !approve;
        say($("done-title"), approve ? "Your TV is signed in." : "Your TV wasn't signed in.");
        say($("done-text"), approve ? "You can close this page." : "You can close this page. To try again, start signing in on the TV.");
        show("done");
      });
    }

    form.addEventListener("submit", function (ev) { ev.preventDefault(); lookup(); });
    $("approve-btn").addEventListener("click", function () { decide(true); });
    $("deny").addEventListener("click", function () { decide(false); });
    if (norm(input.value).length === 8) lookup();
    else input.focus();
  }

  // ---- /setup: first sign-in from a one-time link -------------------------------------------
  function initSetup() {
    var form = $("setup-form");
    var choose = $("choose");
    var hint = $("passkey-hint");
    var hintText = hint.textContent;
    var pkErr = $("passkey-error");
    var signedIn = false;

    // Uses the link once and signs this browser in; later steps reuse that session.
    function session() {
      if (signedIn) return Promise.resolve();
      return api("POST", "/setup", "t=" + encodeURIComponent(form.t.value), { accept: "application/json" }).then(function (r) {
        if (!r.ok) throw { message: messageOf(r) };
        signedIn = true;
      });
    }

    function createPasskey() {
      say(pkErr, "");
      if (!supported) return say(pkErr, "This browser can't make passkeys. Use a password, or open the link on another device.");
      var b = $("create-passkey");
      disableAll(choose, true);
      b.setAttribute("aria-busy", "true");
      say(hint, WAITING);
      session().then(function () {
        return addPasskey("Creating the passkey was cancelled or didn't work. Try again or use a password.");
      }).then(function () {
        show("passkey-done");
      }, function (e) {
        disableAll(choose, false);
        b.setAttribute("aria-busy", "false");
        say(hint, hintText);
        say(pkErr, e.message || GENERIC);
        b.focus();
      });
    }

    function passwordStep() {
      say(pkErr, "");
      var b = $("use-password");
      busy(b, true);
      session().then(function () {
        busy(b, false);
        show("password-step");
        $("new").focus();
      }, function (e) {
        busy(b, false);
        say(pkErr, e.message || GENERIC);
      });
    }

    form.addEventListener("submit", function (ev) {
      ev.preventDefault();
      if (ev.submitter && ev.submitter.value === "password") passwordStep();
      else createPasskey();
    });

    var pw = $("setup-password");
    var input = $("new");
    var err = $("password-error");
    input.addEventListener("input", function () { say(err, ""); invalid(input, false); });
    pw.addEventListener("submit", function (ev) {
      ev.preventDefault();
      say(err, "");
      if (input.value.length < 10) {
        invalid(input, true);
        say(err, "Use at least 10 characters.");
        input.focus();
        return;
      }
      var b = pw.querySelector("button[type=submit]");
      busy(b, true);
      api("POST", "/api/password/change", { "new": input.value }).then(function (r) {
        busy(b, false);
        if (!r.ok) {
          invalid(input, true);
          say(err, messageOf(r));
          input.focus();
          return;
        }
        input.value = "";
        show("password-done");
      });
    });
    $("password-back").addEventListener("click", function () { show("choose"); });
    $("add-password").addEventListener("click", function () { show("password-step"); input.focus(); });
  }

  // ---- /signup and /recover: email, mailed code, then a passkey ----------------------------
  function initEmailFlow(purpose) {
    var next = body.dataset.next || "/account";
    var go = function () { location.assign(next); };
    var signup = purpose === "signup";
    var flow = "", email = "";
    var eForm = $("email-form"), eInput = $("email"), eErr = $("email-error");
    var cForm = $("code-form"), otp = $("otp"), otpErr = $("otp-error");
    var user = $("username"), userErr = $("username-error");

    [[eInput, eErr], [otp, otpErr], [user, userErr]].forEach(function (p) {
      if (p[0]) p[0].addEventListener("input", function () { say(p[1], ""); invalid(p[0], false); });
    });

    function start(button, after) {
      busy(button, true);
      return api("POST", "/api/email/start", { purpose: purpose, email: email }).then(function (r) {
        busy(button, false);
        if (!r.ok) throw { message: messageOf(r) };
        flow = r.data.flow;
        after();
      });
    }

    eForm.addEventListener("submit", function (ev) {
      ev.preventDefault();
      say(eErr, "");
      email = eInput.value.trim();
      if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
        invalid(eInput, true);
        say(eErr, "Enter a valid email address.");
        return eInput.focus();
      }
      start(eForm.querySelector("button[type=submit]"), function () {
        say($("code-text"), signup
          ? "If " + email + " is invited, we sent it a 6-digit code. It works for 10 minutes. Check your spam folder too."
          : "If " + email + " is on a Watchy account, we sent it a 6-digit code. It works for 10 minutes. Check your spam folder too.");
        otp.value = "";
        say($("resend-status"), "");
        show("code");
        otp.focus();
      }).catch(function (e) {
        invalid(eInput, true);
        say(eErr, e.message);
        eInput.focus();
      });
    });

    $("resend").addEventListener("click", function () {
      var b = $("resend");
      say(otpErr, "");
      start(b, function () { done($("resend-status"), "A new code is on its way. Use the newest one."); otp.focus(); })
        .catch(function (e) { say(otpErr, e.message); });
    });
    $("other-email").addEventListener("click", function () { show("start"); eInput.focus(); });

    cForm.addEventListener("submit", function (ev) {
      ev.preventDefault();
      say(otpErr, ""); say(userErr, "");
      var code = otp.value.replace(/\s/g, "");
      if (!/^\d{6}$/.test(code)) {
        invalid(otp, true);
        say(otpErr, "Enter the 6-digit code from the email.");
        return otp.focus();
      }
      var data = { flow: flow, code: code };
      if (signup) {
        data.username = user.value.trim().toLowerCase();
        if (!data.username) {
          invalid(user, true);
          say(userErr, "Pick a username.");
          return user.focus();
        }
      }
      var b = cForm.querySelector("button[type=submit]");
      busy(b, true);
      api("POST", "/api/email/verify", data).then(function (r) {
        busy(b, false);
        if (!r.ok) {
          var taken = signup && (r.status === 409 || /username/i.test(messageOf(r)));
          var target = taken ? user : otp;
          invalid(target, true);
          say(taken ? userErr : otpErr, messageOf(r));
          return target.focus();
        }
        if (!supported) return go();
        say($("passkey-user"), "Signed in as " + r.data.username);
        show("passkey-step");
      });
    });

    var hint = $("passkey-hint"), hintText = hint.textContent;
    $("create-passkey").addEventListener("click", function () {
      var b = $("create-passkey");
      say($("passkey-error"), "");
      busy(b, true);
      say(hint, WAITING);
      addPasskey("Creating the passkey was cancelled or didn't work. Try again.").then(go, function (e) {
        busy(b, false);
        say(hint, hintText);
        say($("passkey-error"), e.message);
      });
    });
    $("passkey-skip").addEventListener("click", go);
    if (eInput.value) eForm.querySelector("button[type=submit]").focus();
    else eInput.focus();
  }

  // ---- /admin: who can sign up -------------------------------------------------------------
  function initAdmin() {
    var dialog = $("confirm");
    var form = $("allow-form"), input = $("allow-email"), fieldErr = $("allow-error");
    var err = $("al-error"), status = $("al-status");
    input.addEventListener("input", function () { say(fieldErr, ""); invalid(input, false); });

    function load() {
      return api("GET", "/api/admin/allowlist").then(function (r) {
        if (r.status === 401) return toLogin();
        if (!r.ok) return say(err, messageOf(r));
        var list = $("allowed");
        list.textContent = "";
        if (!r.data.length) {
          var empty = document.createElement("li");
          empty.className = "empty";
          empty.textContent = "No emails yet. Add one above.";
          list.appendChild(empty);
        }
        r.data.forEach(function (a) {
          var li = document.createElement("li");
          var main = document.createElement("div"); main.className = "item-main";
          var name = document.createElement("div"); name.className = "item-name";
          var n = document.createElement("span"); n.textContent = a.email; name.appendChild(n);
          if (a.username) { var t = document.createElement("span"); t.className = "tag"; t.textContent = "Signed up"; name.appendChild(t); }
          var meta = document.createElement("div"); meta.className = "item-meta";
          meta.textContent = (a.username ? "Account " + a.username + " · " : "Not signed up yet · ") + "Added " + when(a.added_at, true);
          main.appendChild(name); main.appendChild(meta);
          var actions = document.createElement("div"); actions.className = "item-actions";
          var rm = document.createElement("button");
          rm.type = "button"; rm.className = "btn btn-text btn-danger"; rm.textContent = "Remove";
          rm.setAttribute("aria-label", "Remove " + a.email);
          rm.addEventListener("click", function () {
            say($("confirm-title"), "Remove " + a.email + "?");
            say($("confirm-body"), a.username ? "The account " + a.username + " stays. Nobody can sign up with this email again until you add it back." : "They won't be able to sign up with it.");
            say($("confirm-ok"), "Remove");
            var after = function () {
              if (dialog.returnValue !== "ok") return;
              busy(rm, true);
              api("DELETE", "/api/admin/allowlist/" + encodeURIComponent(a.email)).then(function (r) {
                if (r.status === 401) return toLogin();
                busy(rm, false);
                if (!r.ok) return say(err, messageOf(r));
                done(status, a.email + " removed.");
                load();
              });
            };
            if (!dialog.showModal) { dialog.returnValue = "ok"; return after(); }
            dialog.addEventListener("close", function onClose() { dialog.removeEventListener("close", onClose); after(); });
            dialog.returnValue = "";
            dialog.showModal();
            $("confirm-cancel").focus();
          });
          actions.appendChild(rm);
          li.appendChild(main); li.appendChild(actions);
          list.appendChild(li);
        });
      });
    }

    form.addEventListener("submit", function (ev) {
      ev.preventDefault();
      say(err, ""); done(status, "");
      var email = input.value.trim();
      if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
        invalid(input, true);
        say(fieldErr, "Enter a valid email address.");
        return input.focus();
      }
      var b = form.querySelector("button[type=submit]");
      busy(b, true);
      api("POST", "/api/admin/allowlist", { email: email, invite: $("allow-invite").checked }).then(function (r) {
        busy(b, false);
        if (r.status === 401) return toLogin();
        if (!r.ok) { invalid(input, true); say(fieldErr, messageOf(r)); return input.focus(); }
        input.value = "";
        var what = r.data.added ? r.data.email + " can sign up now." : r.data.email + " was already on the list.";
        if (r.data.invited) what += " Invite sent.";
        done(status, what);
        if (r.data.error) say(err, "The invite wasn't sent: " + r.data.error);
        load();
      });
    });

    $("signout").addEventListener("click", function () {
      api("POST", "/api/signout").then(function () { location.assign("/login"); });
    });
    load();
  }

  // ---- /account ---------------------------------------------------------------------------
  function initAccount() {
    var hasPassword = body.dataset.hasPassword === "1";
    var dialog = $("confirm");

    function el(tag, cls, text) {
      var e = document.createElement(tag);
      if (cls) e.className = cls;
      if (text !== undefined) e.textContent = text;
      return e;
    }
    function button(text, cls, label, onClick) {
      var b = el("button", "btn btn-text" + (cls ? " " + cls : ""), text);
      b.type = "button";
      if (label) b.setAttribute("aria-label", label);
      b.addEventListener("click", onClick);
      return b;
    }

    /** Asks in a modal dialog; resolves true when the person confirms. */
    function confirmAction(title, text, action, from) {
      if (!dialog.showModal) return Promise.resolve(true);
      say($("confirm-title"), title);
      say($("confirm-body"), text);
      say($("confirm-ok"), action);
      return new Promise(function (resolve) {
        dialog.addEventListener("close", function onClose() {
          dialog.removeEventListener("close", onClose);
          if (from && document.body.contains(from)) from.focus();
          resolve(dialog.returnValue === "ok");
        });
        dialog.returnValue = "";
        dialog.showModal();
        $("confirm-cancel").focus();
      });
    }

    function row(name, meta, tag) {
      var li = el("li");
      var main = el("div", "item-main");
      var title = el("div", "item-name");
      title.appendChild(el("span", "", name));
      if (tag) title.appendChild(el("span", "tag", tag));
      main.appendChild(title);
      main.appendChild(el("div", "item-meta", meta));
      li.appendChild(main);
      var actions = el("div", "item-actions");
      li.appendChild(actions);
      return { li: li, main: main, actions: actions };
    }

    function loadPasskeys(focusId) {
      var err = $("pk-error");
      return api("GET", "/api/passkeys").then(function (r) {
        if (r.status === 401) return toLogin();
        if (!r.ok) return say(err, messageOf(r));
        var list = $("passkeys");
        list.textContent = "";
        if (!r.data.length) list.appendChild(el("li", "empty", "No passkeys yet."));
        r.data.forEach(function (p) {
          var meta = "Created " + when(p.created_at, true) + " · " + (p.last_used_at ? "Last used " + when(p.last_used_at) : "Not used yet");
          var x = row(p.name, meta);
          var rename = button("Rename", "", "Rename passkey " + p.name, function () { renameForm(x, p); });
          rename.dataset.id = "rename-" + p.id;
          x.actions.appendChild(rename);
          x.actions.appendChild(button("Remove", "btn-danger", "Remove passkey " + p.name, function (ev) {
            var b = ev.currentTarget;
            confirmAction("Remove the passkey “" + p.name + "”?",
              "You won't be able to sign in with it any more. Also delete it from the device's password manager.", "Remove", b)
              .then(function (ok) {
                if (!ok) return;
                say(err, "");
                done($("pk-status"), "");
                busy(b, true);
                api("DELETE", "/api/passkeys/" + encodeURIComponent(p.id)).then(function (r) {
                  if (r.status === 401) return toLogin();
                  busy(b, false);
                  if (!r.ok) return say(err, messageOf(r));
                  done($("pk-status"), "Passkey removed: " + p.name + ".");
                  loadPasskeys();
                });
              });
          }));
          list.appendChild(x.li);
        });
        if (focusId) {
          var f = list.querySelector('[data-id="' + focusId + '"]');
          if (f) f.focus();
        }
      });
    }

    function renameForm(x, p) {
      var form = el("form", "item-main");
      var label = el("label", "", "Passkey name");
      var input = el("input");
      input.type = "text";
      input.value = p.name;
      input.maxLength = 60;
      input.id = "rename-input";
      label.htmlFor = input.id;
      form.appendChild(label);
      form.appendChild(input);
      var save = el("div", "item-actions");
      var cancel = function () { loadPasskeys("rename-" + p.id); };
      var ok = el("button", "btn btn-secondary btn-hug", "Save");
      ok.type = "submit";
      save.appendChild(ok);
      save.appendChild(button("Cancel", "", "", cancel));
      input.addEventListener("keydown", function (ev) { if (ev.key === "Escape") { ev.preventDefault(); cancel(); } });
      form.addEventListener("submit", function (ev) {
        ev.preventDefault();
        busy(ok, true);
        api("PATCH", "/api/passkeys/" + encodeURIComponent(p.id), { name: input.value }).then(function (r) {
          if (r.status === 401) return toLogin();
          if (!r.ok) { busy(ok, false); return say($("pk-error"), messageOf(r)); }
          say($("pk-error"), "");
          loadPasskeys("rename-" + p.id);
        });
      });
      x.li.replaceChild(form, x.main);
      x.li.replaceChild(save, x.actions);
      input.focus();
      input.select();
    }

    function deviceMeta(d) {
      var os = PLATFORMS[d.platform] || d.platform;
      var where = d.kind === "web" ? "Web browser" : d.kind === "app" ? os + " app" : os;
      return where + " · Last seen " + when(d.last_seen_at);
    }

    function loadDevices() {
      var err = $("dev-error");
      return api("GET", "/api/devices").then(function (r) {
        if (r.status === 401) return toLogin();
        if (!r.ok) return say(err, messageOf(r));
        var list = $("devices");
        list.textContent = "";
        r.data.forEach(function (d) {
          var x = row(d.name, deviceMeta(d), d.current ? "This device" : "");
          x.actions.appendChild(button("Sign out", "btn-danger", "Sign out " + d.name, function (ev) {
            var b = ev.currentTarget;
            if (d.current) return signOut(b);
            confirmAction("Sign out " + d.name + "?",
              d.kind === "tv" ? "It stops playing and has to sign in again with a new code." : "It has to sign in again to keep watching.",
              "Sign out", b).then(function (ok) {
              if (!ok) return;
              say(err, "");
              busy(b, true);
              api("DELETE", "/api/devices/" + encodeURIComponent(d.id)).then(function (r) {
                if (r.status === 401) return location.assign("/login");
                busy(b, false);
                if (!r.ok) return say(err, messageOf(r));
                done($("dev-status"), d.name + " is signed out.");
                loadDevices();
              });
            });
          }));
          list.appendChild(x.li);
        });
      });
    }

    // Email: add or change, with a mailed code.
    (function () {
      var form = $("email-change"), open = $("em-open");
      var addr = $("em-address"), addrErr = $("em-address-error");
      var code = $("em-code"), codeErr = $("em-code-error");
      var submit = $("em-submit"), flow = "";
      function reset() {
        flow = "";
        addr.value = ""; code.value = "";
        addr.disabled = false;
        code.closest(".field").hidden = true;
        say(addrErr, ""); say(codeErr, "");
        invalid(addr, false); invalid(code, false);
        say(submit, "Send code");
      }
      function setOpen(on) {
        form.hidden = !on;
        open.hidden = on;
        open.setAttribute("aria-expanded", on ? "true" : "false");
        if (on) { done($("em-status"), ""); addr.focus(); }
        else { reset(); open.focus(); }
      }
      open.addEventListener("click", function () { setOpen(true); });
      $("em-cancel").addEventListener("click", function () { setOpen(false); });
      form.addEventListener("keydown", function (ev) { if (ev.key === "Escape") setOpen(false); });
      addr.addEventListener("input", function () { say(addrErr, ""); invalid(addr, false); });
      code.addEventListener("input", function () { say(codeErr, ""); invalid(code, false); });
      form.addEventListener("submit", function (ev) {
        ev.preventDefault();
        say(addrErr, ""); say(codeErr, "");
        if (!flow) {
          var email = addr.value.trim();
          if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
            invalid(addr, true);
            say(addrErr, "Enter a valid email address.");
            return addr.focus();
          }
          busy(submit, true);
          return api("POST", "/api/email/start", { purpose: "verify", email: email }).then(function (r) {
            busy(submit, false);
            if (r.status === 401) return toLogin();
            if (!r.ok) { invalid(addr, true); say(addrErr, messageOf(r)); return addr.focus(); }
            flow = r.data.flow;
            addr.disabled = true;
            code.closest(".field").hidden = false;
            say(submit, "Verify");
            code.focus();
          });
        }
        var c = code.value.replace(/\s/g, "");
        if (!/^\d{6}$/.test(c)) {
          invalid(code, true);
          say(codeErr, "Enter the 6-digit code from the email.");
          return code.focus();
        }
        busy(submit, true);
        api("POST", "/api/email/verify", { flow: flow, code: c }).then(function (r) {
          busy(submit, false);
          if (r.status === 401) return toLogin();
          if (!r.ok) { invalid(code, true); say(codeErr, messageOf(r)); return code.focus(); }
          say($("em-text"), r.data.email);
          say(open, "Change email");
          var prompt = $("email-prompt");
          if (prompt) prompt.hidden = true;
          setOpen(false);
          done($("em-status"), "Email verified: " + r.data.email + ".");
        });
      });
    })();

    function signOut(b) {
      busy(b, true);
      api("POST", "/api/signout").then(function () { location.assign("/login"); });
    }

    var add = $("add-passkey");
    add.addEventListener("click", function () {
      say($("pk-error"), "");
      done($("pk-status"), "");
      if (!supported) return say($("pk-error"), "This browser can't make passkeys. Try another browser or device.");
      busy(add, true);
      addPasskey("Creating the passkey was cancelled or didn't work. Try again.").then(function (p) {
        busy(add, false);
        done($("pk-status"), "Passkey added: " + p.name + ".");
        loadPasskeys();
      }, function (e) {
        busy(add, false);
        if (e.status === 401) return toLogin();
        say($("pk-error"), e.message);
      });
    });

    // Password: the section button opens an inline form.
    var pw = $("password-change");
    var open = $("pw-open");
    var cur = $("current"), nw = $("new");
    var curErr = $("current-error"), newErr = $("new-error");
    function resetForm() {
      cur.value = ""; nw.value = "";
      say(curErr, ""); say(newErr, "");
      invalid(cur, false); invalid(nw, false);
    }
    function setOpen(on) {
      pw.hidden = !on;
      open.hidden = on;
      open.setAttribute("aria-expanded", on ? "true" : "false");
      if (on) { done($("pw-status"), ""); (hasPassword ? cur : nw).focus(); }
      else { resetForm(); open.focus(); }
    }
    open.addEventListener("click", function () { setOpen(true); });
    $("pw-cancel").addEventListener("click", function () { setOpen(false); });
    pw.addEventListener("keydown", function (ev) { if (ev.key === "Escape") setOpen(false); });
    cur.addEventListener("input", function () { say(curErr, ""); invalid(cur, false); });
    nw.addEventListener("input", function () { say(newErr, ""); invalid(nw, false); });
    pw.addEventListener("submit", function (ev) {
      ev.preventDefault();
      say(curErr, ""); say(newErr, "");
      if (hasPassword && !cur.value) {
        invalid(cur, true);
        say(curErr, "Enter your current password.");
        return cur.focus();
      }
      if (nw.value.length < 10) {
        invalid(nw, true);
        say(newErr, "Use at least 10 characters.");
        return nw.focus();
      }
      var b = pw.querySelector("button[type=submit]");
      busy(b, true);
      api("POST", "/api/password/change", hasPassword ? { current: cur.value, "new": nw.value } : { "new": nw.value }).then(function (r) {
        busy(b, false);
        if (r.status === 401 && hasPassword) {
          invalid(cur, true);
          say(curErr, messageOf(r));
          return cur.focus();
        }
        if (!r.ok) {
          invalid(nw, true);
          say(newErr, messageOf(r));
          return nw.focus();
        }
        var was = hasPassword;
        hasPassword = true;
        cur.closest(".field").hidden = false;
        say($("pw-text"), "A backup for when a passkey isn't at hand.");
        say(open, "Change password");
        setOpen(false);
        done($("pw-status"), was ? "Password changed." : "Password set.");
      });
    });

    $("signout").addEventListener("click", function () { signOut($("signout")); });

    loadPasskeys();
    loadDevices();
  }

  if (page === "login") initLogin();
  else if (page === "authorize") initAuthorize();
  else if (page === "link") initLink();
  else if (page === "setup") initSetup();
  else if (page === "account") initAccount();
  else if (page === "signup" || page === "recover") initEmailFlow(page);
  else if (page === "admin") initAdmin();
})();
