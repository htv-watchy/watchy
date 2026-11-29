/* Downloads page: picks the visitor's OS and links the matching file from the latest release.
   Asset names are a release contract (see watchy-app .github/workflows/app.yml); only the
   suffix is matched, so the version in the file name never has to be written here. */
(function () {
  var APP_REPO = "htv-watchy/watchy-app";

  var PLATFORMS = {
    macos:   { label: "Mac", files: [
      { suffix: "-macos.dmg", name: "Mac (Apple Silicon and Intel), .dmg" } ] },
    windows: { label: "Windows", files: [
      { suffix: "-windows-x64-setup.exe", name: "Windows 10/11 installer, .exe" },
      { suffix: "-windows-x64-portable.zip", name: "Windows portable, .zip (doesn't update itself)" } ] },
    linux:   { label: "Linux", files: [
      { suffix: "-linux-x86_64.AppImage", name: "Any distro, .AppImage (updates itself)" },
      { suffix: "-linux-amd64.deb", name: "Ubuntu / Debian, .deb" },
      { suffix: "-linux-x86_64.rpm", name: "Fedora, .rpm" },
      { suffix: "-linux-x86_64.pkg.tar.zst", name: "Arch, .pkg.tar.zst" } ] }
  };

  function detectOS() {
    var p = ((navigator.userAgentData && navigator.userAgentData.platform) ||
             navigator.platform || "").toLowerCase();
    var ua = navigator.userAgent.toLowerCase();
    if (/iphone|ipad|ipod|android/.test(ua) || (p === "macintel" && navigator.maxTouchPoints > 1)) return "phone";
    if (p.indexOf("mac") === 0 || /mac os x/.test(ua)) return "macos";
    if (p.indexOf("win") === 0 || /windows/.test(ua)) return "windows";
    if (/linux|x11|cros/.test(p + ua)) return "linux";
    return null;
  }

  function latest(repo) {
    var key = "watchy-latest:" + repo, cached = null;
    try { cached = JSON.parse(sessionStorage.getItem(key)); } catch (e) {}
    if (cached) return Promise.resolve(cached);
    return fetch("https://api.github.com/repos/" + repo + "/releases/latest", {
      headers: { Accept: "application/vnd.github+json" }
    }).then(function (r) {
      if (!r.ok) throw new Error("HTTP " + r.status);
      return r.json();
    }).then(function (rel) {
      var slim = { tag: rel.tag_name, url: rel.html_url,
        assets: (rel.assets || []).map(function (a) { return { name: a.name, url: a.browser_download_url }; }) };
      try { sessionStorage.setItem(key, JSON.stringify(slim)); } catch (e) {}
      return slim;
    });
  }

  function find(rel, suffix) {
    for (var i = 0; i < rel.assets.length; i++) {
      if (rel.assets[i].name.slice(-suffix.length) === suffix) return rel.assets[i];
    }
    return null;
  }

  function el(tag, attrs, text) {
    var e = document.createElement(tag);
    for (var k in attrs) e.setAttribute(k, attrs[k]);
    if (text) e.textContent = text;
    return e;
  }

  function render(box) {
    var os = detectOS();
    var primary = box.querySelector("[data-watchy-primary]");
    var others = box.querySelector("[data-watchy-others]");
    var version = box.querySelector("[data-watchy-version]");
    var phone = box.querySelector("[data-watchy-phone]");
    if (os === "phone" && phone) phone.hidden = false;
    var main = PLATFORMS[os] ? os : null;
    if (main) primary.textContent = "Download for " + PLATFORMS[main].label;

    latest(APP_REPO).then(function (rel) {
      version.textContent = "Latest release: " + rel.tag + (main ? " · " + (find(rel, PLATFORMS[main].files[0].suffix) || {}).name : "") + ".";
      if (main) {
        var a = find(rel, PLATFORMS[main].files[0].suffix);
        if (a) { primary.href = a.url; primary.setAttribute("download", ""); }
      }
      others.textContent = "";
      Object.keys(PLATFORMS).forEach(function (k) {
        PLATFORMS[k].files.forEach(function (f, i) {
          if (k === main && i === 0) return;
          var a = find(rel, f.suffix);
          if (!a) return;
          var li = el("li");
          li.appendChild(el("a", { href: a.url }, f.name));
          others.appendChild(li);
        });
      });
      var all = el("li");
      all.appendChild(el("a", { href: rel.url }, "All files on release " + rel.tag));
      others.appendChild(all);
    }).catch(function () {
      version.textContent = "Couldn't reach GitHub just now. The button opens the latest release page instead.";
    });
  }

  function init() {
    var boxes = document.querySelectorAll("[data-watchy-download]");
    for (var i = 0; i < boxes.length; i++) render(boxes[i]);
  }
  if (window.document$ && window.document$.subscribe) window.document$.subscribe(init);
  else if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", init);
  else init();
})();
