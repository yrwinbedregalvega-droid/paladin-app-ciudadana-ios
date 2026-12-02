const VAPID_PUBLIC_KEY = 'BDRpF_7GWuxQvIS6fdSGEoBJDUhwqNS7OvQmlE5L46C6I2h2uXHUStYs6lMt9LJjgZsQK895IBTGI7w4tZ0qRbQ';

function urlBase64ToUint8Array(base64String) {
  const padding = '='.repeat((4 - base64String.length % 4) % 4);
  const base64 = (base64String + padding)
    .replace(/-/g, '+')
    .replace(/_/g, '/');
  const rawData = window.atob(base64);
  const outputArray = new Uint8Array(rawData.length);
  for (let i = 0; i < rawData.length; ++i) {
    outputArray[i] = rawData.charCodeAt(i);
  }
  return outputArray;
}

function detectAppleWebInfo() {
  const ua = (navigator && navigator.userAgent) ? navigator.userAgent : '';
  const platform = (navigator && navigator.platform) ? navigator.platform : '';
  const maxTouch = (navigator && typeof navigator.maxTouchPoints === 'number') ? navigator.maxTouchPoints : 0;
  const isIos = /iPad|iPhone|iPod/i.test(ua) || (platform === 'MacIntel' && maxTouch > 1);
  const isSafari = /Safari/i.test(ua) && !/Chrome|Chromium|CriOS|FxiOS|Edg|EdgiOS|OPiOS|OPR/i.test(ua);
  const isStandalone = Boolean(
    (window.matchMedia && window.matchMedia('(display-mode: standalone)').matches) ||
    (navigator && navigator.standalone === true)
  );
  return { isIos, isSafari, isStandalone };
}

window.paladinGetBrowserInfo = function () {
  try {
    const info = detectAppleWebInfo();
    const supportsNotification = typeof window.Notification !== 'undefined' &&
      typeof window.Notification.requestPermission === 'function';
    const supportsServiceWorker = Boolean(navigator && 'serviceWorker' in navigator);
    const supportsPushManager = 'PushManager' in window;
    const isSecureContext = Boolean(window.isSecureContext);
    const supportsPush = isSecureContext && supportsServiceWorker && supportsPushManager && supportsNotification;
    const notificationPermission = supportsNotification
      ? String(window.Notification.permission || 'default')
      : 'unsupported';

    return JSON.stringify({
      isIos: info.isIos,
      isSafari: info.isSafari,
      isStandalone: info.isStandalone,
      isSecureContext: isSecureContext,
      hasGeolocation: Boolean(navigator && navigator.geolocation),
      hasMediaDevices: Boolean(navigator && navigator.mediaDevices && typeof navigator.mediaDevices.getUserMedia === 'function'),
      supportsNotification: supportsNotification,
      supportsPush: supportsPush,
      notificationPermission: notificationPermission
    });
  } catch (e) {
    return JSON.stringify({
      isIos: false,
      isSafari: false,
      isStandalone: false,
      isSecureContext: Boolean(window.isSecureContext),
      hasGeolocation: Boolean(navigator && navigator.geolocation),
      hasMediaDevices: false,
      supportsNotification: false,
      supportsPush: false,
      notificationPermission: 'unsupported'
    });
  }
};

let _paladinAudioUnlocked = false;
let _paladinAudioCtx = null;

function _paladinAudioUnlockHandler() {
  window.paladinUnlockAudio();
  if (_paladinAudioUnlocked) {
    ['touchend', 'click', 'keydown'].forEach(function (evtName) {
      window.removeEventListener(evtName, _paladinAudioUnlockHandler, { capture: true });
    });
  }
}

window.paladinUnlockAudio = function () {
  if (_paladinAudioUnlocked) return;
  try {
    const AudioCtx = window.AudioContext || window.webkitAudioContext;
    if (!AudioCtx) {
      _paladinAudioUnlocked = true;
      return;
    }
    if (!_paladinAudioCtx) {
      _paladinAudioCtx = new AudioCtx();
    }
    if (_paladinAudioCtx.state === 'suspended') {
      _paladinAudioCtx.resume().catch(function () { });
    }
    const buffer = _paladinAudioCtx.createBuffer(1, 1, 22050);
    const source = _paladinAudioCtx.createBufferSource();
    source.buffer = buffer;
    source.connect(_paladinAudioCtx.destination);
    if (typeof source.start === 'function') {
      source.start(0);
    }
    _paladinAudioUnlocked = true;
  } catch (e) { }
};

// Desbloquear audio WebKit/Chromium al primer gesto del usuario y retirar listeners después
['touchend', 'click', 'keydown'].forEach(function (evtName) {
  window.addEventListener(evtName, _paladinAudioUnlockHandler, { passive: true, capture: true });
});

let _paladinLastTheme = null;

window.paladinSyncWebTheme = function (primaryHex, appName, isLightBar) {
  try {
    let hex = String(primaryHex || '').trim();
    if (!hex) return;
    if (hex.charAt(0) !== '#') hex = '#' + hex;
    if (!/^#[0-9a-fA-F]{6}$/.test(hex)) return;
    hex = hex.toUpperCase();

    const cleanName = String(appName || '').trim();
    _paladinLastTheme = { hex: hex, appName: cleanName, isLightBar: Boolean(isLightBar) };

    if (document.documentElement) {
      document.documentElement.style.setProperty('--paladin-splash-bg', hex);
      document.documentElement.style.backgroundColor = hex;
    }
    if (document.body) {
      document.body.style.backgroundColor = hex;
    }

    if (document.head) {
      // Eliminar meta tags condicionados por prefers-color-scheme para que nunca sobrescriban el tema
      const oldMetas = document.head.querySelectorAll('meta[name="theme-color"]');
      for (let i = 0; i < oldMetas.length; i++) {
        oldMetas[i].parentNode.removeChild(oldMetas[i]);
      }
      // Re-insertar un <meta name="theme-color"> fresco fuerza el repintado inmediato en Safari iOS y Chrome Android
      const meta = document.createElement('meta');
      meta.id = 'paladin-theme-color';
      meta.name = 'theme-color';
      meta.content = hex;
      document.head.appendChild(meta);

      let appleBarMeta = document.head.querySelector('meta[name="apple-mobile-web-app-status-bar-style"]');
      if (!appleBarMeta) {
        appleBarMeta = document.createElement('meta');
        appleBarMeta.name = 'apple-mobile-web-app-status-bar-style';
        document.head.appendChild(appleBarMeta);
      }
      appleBarMeta.setAttribute('content', 'black-translucent');

      if (cleanName) {
        const pwaName = typeof window.__paladinResolvePwaName === 'function'
          ? window.__paladinResolvePwaName(cleanName)
          : (!cleanName || /^palad[ií]n(\s+v?\d+(\.\d+)*)?$/i.test(cleanName) ? 'App Ciudadana' : cleanName);
        document.title = pwaName === 'App Ciudadana' ? 'App Ciudadana' : (pwaName + ' - App Ciudadana');
        let appleTitle = document.head.querySelector('meta[name="apple-mobile-web-app-title"]');
        if (!appleTitle) {
          appleTitle = document.createElement('meta');
          appleTitle.name = 'apple-mobile-web-app-title';
          document.head.appendChild(appleTitle);
        }
        appleTitle.setAttribute('content', pwaName.slice(0, 18));
      }
    }

    try {
      localStorage.setItem('paladin_web_theme_v1', JSON.stringify({
        hex: hex,
        appName: cleanName,
        isLightBar: Boolean(isLightBar)
      }));
    } catch (_) { }
  } catch (_) { }
};

window.paladinSetPlatformViewsInteractive = function (interactive) {
  try {
    if (document.body) {
      document.body.classList.toggle('paladin-modal-open', !interactive);
    }
  } catch (_) { }
};

(function setupSafariViewportRecovery() {
  function isTextInputFocused() {
    try {
      const el = document.activeElement;
      if (!el) return false;
      const tag = (el.tagName || '').toUpperCase();
      return tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT' || Boolean(el.isContentEditable);
    } catch (_) {
      return false;
    }
  }

  let resizeTimer = null;
  function recoverSafariViewport(reapplyTheme) {
    try {
      if (!isTextInputFocused()) {
        window.scrollTo(0, 0);
        if (document.documentElement) document.documentElement.scrollTop = 0;
        if (document.body) document.body.scrollTop = 0;
      }
      if (resizeTimer) clearTimeout(resizeTimer);
      resizeTimer = setTimeout(function () {
        try {
          window.dispatchEvent(new Event('resize'));
        } catch (_) { }
      }, 120);
      if (reapplyTheme && _paladinLastTheme) {
        window.paladinSyncWebTheme(
          _paladinLastTheme.hex,
          _paladinLastTheme.appName,
          _paladinLastTheme.isLightBar
        );
      }
    } catch (_) { }
  }

  window.addEventListener('focusout', function () {
    setTimeout(function () { recoverSafariViewport(false); }, 120);
  }, { passive: true });

  document.addEventListener('visibilitychange', function () {
    if (document.visibilityState === 'visible') {
      recoverSafariViewport(true);
    }
  });

  window.addEventListener('orientationchange', function () {
    setTimeout(function () { recoverSafariViewport(true); }, 200);
  }, { passive: true });

  window.addEventListener('pageshow', function (evt) {
    if (evt && evt.persisted) {
      window.location.reload();
    } else {
      recoverSafariViewport(true);
    }
  });

  if (window.visualViewport) {
    let vvTimer = null;
    function onVisualViewportChange() {
      if (vvTimer) clearTimeout(vvTimer);
      vvTimer = setTimeout(function () {
        if (!isTextInputFocused() && (window.scrollY !== 0 || window.scrollX !== 0)) {
          window.scrollTo(0, 0);
        }
      }, 100);
    }
    window.visualViewport.addEventListener('scroll', onVisualViewportChange, { passive: true });
    window.visualViewport.addEventListener('resize', onVisualViewportChange, { passive: true });
  }
})();

window.paladinRequestGeolocation = function () {
  return new Promise(function (resolve) {
    try {
      if (!navigator || !navigator.geolocation) {
        resolve(JSON.stringify({ ok: false, status: 'unsupported' }));
        return;
      }

      navigator.geolocation.getCurrentPosition(
        function (pos) {
          resolve(JSON.stringify({
            ok: true,
            status: 'granted',
            lat: pos.coords ? pos.coords.latitude : null,
            lon: pos.coords ? pos.coords.longitude : null
          }));
        },
        function (err) {
          if (err && err.code === 1) {
            resolve(JSON.stringify({ ok: false, status: 'denied', code: 1 }));
            return;
          }
          // Respaldo rápido si el GPS de alta precisión demora en interiores (iOS/Android)
          navigator.geolocation.getCurrentPosition(
            function (pos2) {
              resolve(JSON.stringify({
                ok: true,
                status: 'granted',
                lat: pos2.coords ? pos2.coords.latitude : null,
                lon: pos2.coords ? pos2.coords.longitude : null
              }));
            },
            function (err2) {
              if (err2 && err2.code === 1) {
                resolve(JSON.stringify({ ok: false, status: 'denied', code: 1 }));
              } else {
                // El usuario permitió ubicación o no la denegó; solo hubo demora satelital
                resolve(JSON.stringify({ ok: true, status: 'granted_timeout', code: err2 ? err2.code : 3 }));
              }
            },
            { enableHighAccuracy: false, timeout: 4500, maximumAge: 300000 }
          );
        },
        { enableHighAccuracy: true, timeout: 7500, maximumAge: 60000 }
      );
    } catch (e) {
      resolve(JSON.stringify({ ok: false, status: 'denied', error: String(e) }));
    }
  });
};

window.paladinRequestCameraAndMic = async function () {
  let camera = false;
  let microphone = false;
  try {
    if (!navigator || !navigator.mediaDevices || typeof navigator.mediaDevices.getUserMedia !== 'function') {
      return JSON.stringify({ camera: false, microphone: false, status: 'unsupported' });
    }
    try {
      const stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'user' }, audio: true });
      camera = stream.getVideoTracks().length > 0;
      microphone = stream.getAudioTracks().length > 0;
      stream.getTracks().forEach(function (t) { t.stop(); });
      return JSON.stringify({ camera, microphone, status: 'granted' });
    } catch (combinedErr) {
      // Si falló video+audio juntos (p.ej. dispositivo sin cámara), intentar solo audio y luego solo video
      try {
        const audioStream = await navigator.mediaDevices.getUserMedia({ audio: true, video: false });
        microphone = audioStream.getAudioTracks().length > 0;
        audioStream.getTracks().forEach(function (t) { t.stop(); });
      } catch (_) { }
      if (!microphone) {
        try {
          const videoStream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'user' }, audio: false });
          camera = videoStream.getVideoTracks().length > 0;
          videoStream.getTracks().forEach(function (t) { t.stop(); });
        } catch (_) { }
      }
      return JSON.stringify({ camera, microphone, status: (camera || microphone) ? 'partial' : 'denied' });
    }
  } catch (e) {
    return JSON.stringify({ camera: false, microphone: false, status: 'error' });
  }
};

function requestNotificationPermissionCompat() {
  if (typeof window.Notification === 'undefined' || typeof window.Notification.requestPermission !== 'function') {
    return Promise.resolve('unsupported');
  }
  if (window.Notification.permission && window.Notification.permission !== 'default') {
    return Promise.resolve(window.Notification.permission);
  }
  return new Promise(function (resolve) {
    try {
      const maybePromise = window.Notification.requestPermission(function (cbResult) {
        resolve(cbResult || 'denied');
      });
      if (maybePromise && typeof maybePromise.then === 'function') {
        maybePromise.then(resolve, function () { resolve('denied'); });
      }
    } catch (e) {
      resolve('denied');
    }
  });
}

window.requestPushPermission = async function () {
  try {
    const info = detectAppleWebInfo();
    if (!window.isSecureContext || !('serviceWorker' in navigator) || !('PushManager' in window) || typeof window.Notification === 'undefined') {
      if (info.isIos && !info.isStandalone) {
        return 'UNSUPPORTED_IOS_TAB';
      }
      return 'UNSUPPORTED';
    }

    const permission = await requestNotificationPermissionCompat();
    if (permission !== 'granted') {
      return 'DENIED';
    }

    await navigator.serviceWorker.register('/ciudadana/sw.js', { scope: '/ciudadana/' });
    // Indispensable en Safari iOS 16.4+: esperar a que el SW quede activo antes de pushManager.subscribe()
    const readyRegistration = await navigator.serviceWorker.ready;
    if (!readyRegistration || !readyRegistration.pushManager) {
      return 'UNSUPPORTED';
    }

    let subscription = await readyRegistration.pushManager.getSubscription();
    if (subscription) {
      return JSON.stringify(subscription);
    }

    const convertedVapidKey = urlBase64ToUint8Array(VAPID_PUBLIC_KEY);
    subscription = await readyRegistration.pushManager.subscribe({
      userVisibleOnly: true,
      applicationServerKey: convertedVapidKey
    });

    return JSON.stringify(subscription);
  } catch (error) {
    console.error('Error requesting push permission:', error);
    return 'ERROR:' + (error && error.message ? error.message : String(error));
  }
};

if (typeof navigator !== 'undefined' && 'serviceWorker' in navigator && navigator.serviceWorker && typeof navigator.serviceWorker.addEventListener === 'function') {
  navigator.serviceWorker.addEventListener('message', function (event) {
    if (event.data && event.data.type === 'PUSH_CLICKED') {
      if (typeof window.onPushClickedFromJS === 'function') {
        window.onPushClickedFromJS();
      }
    }
  });
}

window.paladinTryCloseWindow = function () {
  try {
    window.close();
  } catch (_) {}
  if (window.closed) return true;
  try {
    window.open('', '_self');
    window.close();
  } catch (_) {}
  return Boolean(window.closed);
};

window.paladinReloadApp = function () {
  try {
    window.location.reload();
  } catch (_) {}
};

window.paladinUpdateAndReloadApp = async function () {
  try {
    if (typeof window !== 'undefined' && 'caches' in window && window.caches) {
      const keys = await window.caches.keys();
      await Promise.all(
        keys
          .filter(function (k) {
            return k.indexOf('paladin-ciudadana-') === 0 || k.indexOf('flutter-') === 0;
          })
          .map(function (k) {
            return window.caches.delete(k);
          })
      );
    }
  } catch (_) {}
  try {
    if (typeof navigator !== 'undefined' && 'serviceWorker' in navigator && navigator.serviceWorker) {
      const regs = await navigator.serviceWorker.getRegistrations();
      await Promise.all(
        regs.map(function (reg) {
          return reg.unregister();
        })
      );
    }
  } catch (_) {}
  try {
    const url = new URL(window.location.href);
    url.searchParams.set('_u', String(Date.now()));
    window.location.replace(url.toString());
  } catch (_) {
    try {
      window.location.reload();
    } catch (__) {}
  }
};

window.paladinRedirectToUrl = function (url) {
  try {
    const target = String(url || '').trim();
    if (!/^https?:\/\//i.test(target)) return false;
    window.location.replace(target);
    return true;
  } catch (_) {
    try {
      window.location.href = String(url || '');
      return true;
    } catch (__) {
      return false;
    }
  }
};

// Pre-registrar Service Worker tras finalizar la carga inicial para cachear motor/activos
// sin competir por ancho de banda durante el primer arranque ni solicitar permiso Push prematuro.
if (typeof window !== 'undefined' && typeof navigator !== 'undefined' && 'serviceWorker' in navigator && window.isSecureContext) {
  window.addEventListener('load', function () {
    setTimeout(function () {
      try {
        navigator.serviceWorker.register('/ciudadana/sw.js', { scope: '/ciudadana/' }).catch(function () { });
      } catch (_) { }
    }, 1200);
  }, { once: true });
}
