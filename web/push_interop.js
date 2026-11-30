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

window.paladinUnlockAudio = function () {
  if (_paladinAudioUnlocked) return;
  try {
    const AudioCtx = window.AudioContext || window.webkitAudioContext;
    if (!AudioCtx) return;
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

// Desbloquear audio WebKit/Chromium al primer gesto del usuario
['touchend', 'click', 'keydown'].forEach(function (evtName) {
  window.addEventListener(evtName, function () {
    window.paladinUnlockAudio();
  }, { passive: true, capture: true });
});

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
