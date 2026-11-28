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
  var PLATFORMS = {
    web: "browser", macos: "Mac", windows: "Windows", linux: "Linux", ios: "iPhone or iPad",
    android: "Android", androidtv: "Android TV", tizen: "Samsung TV"
  };
  var KINDS = { web: "Website", app: "App", tv: "TV" };

  function api(method, path, data) {
    var init = { method: method, credentials: "same-origin", headers: {} };
    if (data !== undefined) {
      init.headers["content-type"] = "application/json";
      init.body = JSON.stringify(data);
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

  function busy(button, on) {
    if (!button) return;
    button.disabled = on;
    button.setAttribute("aria-busy", on ? "true" : "false");
  }

  function toLogin() {
    location.assign("/login?next=" + encodeURIComponent(location.pathname + location.search));
  }

  function date(iso) {
    if (!iso) return "";
    return new Date(iso).toLocaleDateString(undefined, { month: "short", day: "numeric", year: "numeric" });
  }

  /** Passkey ceremony errors: a cancel is quiet, the rest get a short message. */
  function ceremonyMessage(e) {
    var name = e && (e.name || (e.cause && e.cause.name));
    if (name === "NotAllowedError" || name === "AbortError" || (e && e.code === "ERROR_CEREMONY_ABORTED")) return "";
    if (name === "InvalidStateError" || (e && e.code === "ERROR_AUTHENTICATOR_PREVIOUSLY_REGISTERED")) {
      return "This device already has a passkey for Watchy.";
    }
    return "That didn't work. Try again, or use your password.";
  }

  function addPasskey() {
    return api("POST", "/api/passkey/register/options", {}).then(function (r) {
      if (!r.ok) throw { message: messageOf(r), status: r.status };
      return W.startRegistration({ optionsJSON: r.data }).then(function (credential) {
        return api("POST", "/api/passkey/register/verify", { credential: credential });
      }, function (e) { throw { message: ceremonyMessage(e) }; });
    }).then(function (r) {
      if (!r.ok) throw { message: messageOf(r), status: r.status };
      return r.data;
    });
  }

  function passkeySignIn(autofill) {
    return api("POST", "/api/passkey/options", {}).then(function (r) {
      if (!r.ok) throw { message: messageOf(r) };
      return W.startAuthentication({ optionsJSON: r.data, useBrowserAutofill: autofill }).catch(function (e) {
        throw { message: ceremonyMessage(e) };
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
    var err = $("error");
    var go = function () { location.assign(next); };
    var supported = W && W.browserSupportsWebAuthn();
    var passkey = $("passkey");

    passkey.addEventListener("click", function () {
      say(err, "");
      if (!supported) {
        say(err, "This browser can't use passkeys. Sign in with your password instead.");
        return;
      }
      busy(passkey, true);
      passkeySignIn(false).then(go, function (e) {
        busy(passkey, false);
        say(err, e && typeof e.message === "string" ? e.message : GENERIC);
      });
    });

    // Offer saved passkeys in the username field's autofill (conditional UI).
    if (supported && W.browserSupportsWebAuthnAutofill) {
      W.browserSupportsWebAuthnAutofill().then(function (ok) {
        if (ok) passkeySignIn(true).then(go, function () {});
      });
    }

    var form = $("password-form");
    form.addEventListener("submit", function (ev) {
      ev.preventDefault();
      say(err, "");
      var u = form.username, p = form.password;
      u.removeAttribute("aria-invalid");
      p.removeAttribute("aria-invalid");
      if (!u.value.trim() || !p.value) {
        if (!u.value.trim()) u.setAttribute("aria-invalid", "true");
        if (!p.value) p.setAttribute("aria-invalid", "true");
        say(err, "Enter your username and password.");
        (u.value.trim() ? p : u).focus();
        return;
      }
      var button = form.querySelector("button[type=submit]");
      busy(button, true);
      api("POST", "/api/password", { username: u.value.trim(), password: p.value }).then(function (r) {
        if (!r.ok) {
          busy(button, false);
          say(err, messageOf(r));
          p.value = "";
          p.focus();
          return;
        }
        offerPasskey(r.data.username, go);
      });
    });

    function offerPasskey(username, done) {
      var key = "watchy.passkey-offer." + username;
      var asked = false;
      try { asked = localStorage.getItem(key) === "1"; } catch (e) { /* private mode */ }
      if (!supported || asked) return done();
      api("GET", "/api/passkeys").then(function (r) {
        if (!r.ok || r.data.length) return done();
        var remember = function () { try { localStorage.setItem(key, "1"); } catch (e) { /* ignore */ } };
        $("signin").hidden = true;
        $("offer").hidden = false;
        $("offer-add").focus();
        $("offer-skip").addEventListener("click", function () { remember(); done(); });
        $("offer-add").addEventListener("click", function () {
          var b = $("offer-add");
          busy(b, true);
          say($("offer-error"), "");
          addPasskey().then(function () { remember(); done(); }, function (e) {
            busy(b, false);
            say($("offer-error"), e.message);
          });
        });
      });
    }
  }

  // ---- /link: approve a TV --------------------------------------------------------------
  function initLink() {
    var err = $("error");
    var form = $("code-form");
    var input = $("code");
    var code = "";
    var norm = function (s) { return s.toUpperCase().replace(/[^A-Z0-9]/g, ""); };

    function lookup() {
      say(err, "");
      code = norm(input.value);
      input.removeAttribute("aria-invalid");
      if (code.length !== 8) {
        input.setAttribute("aria-invalid", "true");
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
          input.setAttribute("aria-invalid", "true");
          say(err, messageOf(r));
          input.focus();
          return;
        }
        $("approve-title").textContent = "Approve sign-in on " + r.data.name + " (" + (PLATFORMS[r.data.platform] || r.data.platform) + ")?";
        $("approve-code").textContent = code.slice(0, 4) + "-" + code.slice(4);
        $("enter").hidden = true;
        $("approve").hidden = false;
        $("approve-title").setAttribute("tabindex", "-1");
        $("approve-title").focus();
      });
    }

    function decide(approve) {
      say(err, "");
      var a = $("approve-btn"), d = $("deny");
      busy(a, true);
      busy(d, true);
      api("POST", "/api/device/approve", { user_code: code, approve: approve }).then(function (r) {
        if (r.status === 401) return toLogin();
        if (!r.ok) {
          busy(a, false);
          busy(d, false);
          say(err, messageOf(r));
          return;
        }
        $("approve").hidden = true;
        $("done").hidden = false;
        $("done-title").textContent = approve ? "Your TV is signing in" : "Sign-in denied";
        $("done-text").textContent = approve
          ? "It takes a few seconds. You can close this page."
          : "The TV wasn't signed in. If you didn't start this, you can ignore it.";
        $("done-title").setAttribute("tabindex", "-1");
        $("done-title").focus();
      });
    }

    form.addEventListener("submit", function (ev) { ev.preventDefault(); lookup(); });
    $("approve-btn").addEventListener("click", function () { decide(true); });
    $("deny").addEventListener("click", function () { decide(false); });
    if (norm(input.value).length === 8) lookup();
    else input.focus();
  }

  // ---- /account ---------------------------------------------------------------------------
  function initAccount() {
    var hasPassword = body.dataset.hasPassword === "1";

    function el(tag, cls, text) {
      var e = document.createElement(tag);
      if (cls) e.className = cls;
      if (text !== undefined) e.textContent = text;
      return e;
    }
    function button(text, cls, onClick) {
      var b = el("button", "btn btn-sm " + cls, text);
      b.type = "button";
      b.addEventListener("click", onClick);
      return b;
    }
    /** A destructive button that asks once more in place instead of a dialog. */
    function confirmButton(text, confirmText, onConfirm) {
      var armed = false, timer;
      var b = button(text, "btn-danger", function () {
        if (!armed) {
          armed = true;
          b.textContent = confirmText;
          timer = setTimeout(function () { armed = false; b.textContent = text; }, 4000);
          return;
        }
        clearTimeout(timer);
        onConfirm(b);
      });
      return b;
    }

    function loadPasskeys() {
      var err = $("pk-error");
      return api("GET", "/api/passkeys").then(function (r) {
        if (r.status === 401) return toLogin();
        if (!r.ok) return say(err, messageOf(r));
        var list = $("passkeys");
        list.textContent = "";
        if (!r.data.length) list.appendChild(el("li", "dim", "No passkeys yet."));
        r.data.forEach(function (p) {
          var li = el("li");
          var main = el("div", "item-main");
          var name = el("div", "item-name", p.name);
          var meta = el("div", "item-meta", "Added " + date(p.created_at) + (p.last_used_at ? " · Last used " + date(p.last_used_at) : ""));
          main.appendChild(name);
          main.appendChild(meta);
          var actions = el("div", "item-actions");
          actions.appendChild(button("Rename", "btn-quiet", function () { rename(li, main, actions, p); }));
          actions.appendChild(confirmButton("Remove", "Remove it?", function (b) {
            busy(b, true);
            api("DELETE", "/api/passkeys/" + encodeURIComponent(p.id)).then(function (r) {
              if (r.status === 401) return toLogin();
              if (!r.ok) { busy(b, false); return say(err, messageOf(r)); }
              say(err, "");
              loadPasskeys();
            });
          }));
          li.appendChild(main);
          li.appendChild(actions);
          list.appendChild(li);
        });
      });
    }

    function rename(li, main, actions, p) {
      var form = el("form", "item-main");
      var label = el("label", "", "Passkey name");
      var input = el("input");
      input.type = "text";
      input.value = p.name;
      input.maxLength = 60;
      input.id = "rename-" + Math.random().toString(36).slice(2);
      label.htmlFor = input.id;
      form.appendChild(label);
      form.appendChild(input);
      var save = el("div", "item-actions");
      var cancel = button("Cancel", "btn-quiet", function () { loadPasskeys(); });
      var ok = el("button", "btn btn-sm btn-primary", "Save");
      ok.type = "submit";
      save.appendChild(cancel);
      save.appendChild(ok);
      form.addEventListener("submit", function (ev) {
        ev.preventDefault();
        busy(ok, true);
        api("PATCH", "/api/passkeys/" + encodeURIComponent(p.id), { name: input.value }).then(function (r) {
          if (r.status === 401) return toLogin();
          if (!r.ok) { busy(ok, false); return say($("pk-error"), messageOf(r)); }
          say($("pk-error"), "");
          loadPasskeys();
        });
      });
      li.replaceChild(form, main);
      li.replaceChild(save, actions);
      input.focus();
      input.select();
    }

    function loadDevices() {
      var err = $("dev-error");
      return api("GET", "/api/devices").then(function (r) {
        if (r.status === 401) return toLogin();
        if (!r.ok) return say(err, messageOf(r));
        var list = $("devices");
        list.textContent = "";
        r.data.forEach(function (d) {
          var li = el("li");
          var main = el("div", "item-main");
          var name = el("div", "item-name", d.name);
          if (d.current) name.appendChild(el("span", "badge", "This browser"));
          var where = d.kind === "web" && d.platform === "web" ? "Browser" : (KINDS[d.kind] || d.kind) + " · " + (PLATFORMS[d.platform] || d.platform);
          main.appendChild(name);
          main.appendChild(el("div", "item-meta", where + " · Last active " + date(d.last_seen_at)));
          var actions = el("div", "item-actions");
          actions.appendChild(confirmButton("Sign out", "Sign out?", function (b) {
            busy(b, true);
            api("DELETE", "/api/devices/" + encodeURIComponent(d.id)).then(function (r) {
              if (d.current || r.status === 401) return location.assign("/login");
              if (!r.ok) { busy(b, false); return say(err, messageOf(r)); }
              say(err, "");
              loadDevices();
            });
          }));
          li.appendChild(main);
          li.appendChild(actions);
          list.appendChild(li);
        });
      });
    }

    var add = $("add-passkey");
    add.addEventListener("click", function () {
      say($("pk-error"), "");
      if (!(W && W.browserSupportsWebAuthn())) {
        return say($("pk-error"), "This browser can't make passkeys. Try another browser or device.");
      }
      busy(add, true);
      addPasskey().then(function () {
        busy(add, false);
        var notice = $("setup-notice");
        if (notice) notice.hidden = true;
        loadPasskeys();
      }, function (e) {
        busy(add, false);
        if (e.status === 401) return toLogin();
        say($("pk-error"), e.message);
      });
    });

    var pw = $("password-change");
    pw.addEventListener("submit", function (ev) {
      ev.preventDefault();
      say($("pw-error"), "");
      say($("pw-status"), "");
      var next = pw["new"].value;
      if (next.length < 10) {
        pw["new"].setAttribute("aria-invalid", "true");
        say($("pw-error"), "Use at least 10 characters.");
        pw["new"].focus();
        return;
      }
      pw["new"].removeAttribute("aria-invalid");
      var b = pw.querySelector("button[type=submit]");
      busy(b, true);
      api("POST", "/api/password/change", { current: pw.current.value, "new": next }).then(function (r) {
        busy(b, false);
        if (!r.ok) return say($("pw-error"), messageOf(r));
        say($("pw-status"), hasPassword ? "Password changed." : "Password set.");
        hasPassword = true;
        pw.current.closest(".field").hidden = false;
        pw.querySelector("label[for=new]").textContent = "New password";
        b.textContent = "Change password";
        pw.current.value = "";
        pw["new"].value = "";
        var notice = $("setup-notice");
        if (notice) notice.hidden = true;
      });
    });

    $("signout").addEventListener("click", function () {
      busy($("signout"), true);
      api("POST", "/api/signout").then(function () { location.assign("/login"); });
    });

    loadPasskeys();
    loadDevices();
  }

  if (page === "login") initLogin();
  else if (page === "link") initLink();
  else if (page === "account") initAccount();
})();
