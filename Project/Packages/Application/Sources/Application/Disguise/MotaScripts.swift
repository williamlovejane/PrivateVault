//
//  MotaScripts.swift
//  Application
//
//  JavaScript injected into the disguised game.
//
//  1. `storage` replaces the engine's localforage backend with an in-memory
//     copy of the native store (see MotaStorage) and writes through to Swift.
//  2. `gestures` adds the hidden entry. It takes two steps on purpose: a
//     2.5 s press on the empty toolbar strip (the only feedback is a haptic
//     buzz), then three quick taps in the bottom-left corner. Neither spot
//     has a visible control, so nothing gives the entry away, and a single
//     stray press cannot open the vault on its own.
//

import Foundation

enum MotaScripts {
	static func seed(_ json: String) -> String {
		"window.__motaSeed = \(json);"
	}

	static let storage = """
	// If localStorage is unavailable for this origin the engine's guid
	// helper throws, so keep a memory-only stand-in ready.
	(function () {
		try {
			window.localStorage.setItem('__probe', '1');
			window.localStorage.removeItem('__probe');
		} catch (e) {
			var memory = {};
			var shim = {
				getItem: function (key) {
					return Object.prototype.hasOwnProperty.call(memory, key) ? memory[key] : null;
				},
				setItem: function (key, value) { memory[key] = String(value); },
				removeItem: function (key) { delete memory[key]; },
				clear: function () { memory = {}; },
				key: function (index) { return Object.keys(memory)[index] || null; }
			};
			try {
				Object.defineProperty(window, 'localStorage', { value: shim, configurable: true });
			} catch (e) {}
		}
	})();
	(function () {
		var store = Object.assign({}, window.__motaSeed || {});
		function post(message) {
			try { window.webkit.messageHandlers.mota.postMessage(message); } catch (e) {}
		}
		function reply(id, error, value) {
			setTimeout(function () {
				var callback = window.core && core['__callback' + id];
				if (callback) { try { callback(error, value); } catch (e) {} }
			}, 0);
		}
		window.jsinterface = {
			setLocalForage: function (id, name, value) {
				store[name] = value;
				post({ t: 'set', k: name, v: value });
				reply(id, null);
			},
			getLocalForage: function (id, name) {
				var value = Object.prototype.hasOwnProperty.call(store, name) ? store[name] : null;
				reply(id, null, value);
			},
			removeLocalForage: function (id, name) {
				delete store[name];
				post({ t: 'del', k: name });
				reply(id, null);
			},
			clearLocalForage: function (id) {
				store = {};
				post({ t: 'clear' });
				reply(id, null);
			},
			iterateLocalForage: function (id) {
				var iterator = window.core && core['__iter' + id];
				var index = 0;
				for (var key in store) {
					if (!Object.prototype.hasOwnProperty.call(store, key)) continue;
					if (iterator) { try { iterator(store[key], key, index); } catch (e) {} }
					index++;
				}
				reply(id, null);
			},
			keysLocalForage: function (id) {
				reply(id, null, Object.keys(store));
			},
			lengthLocalForage: function (id) {
				reply(id, null, Object.keys(store).length);
			}
		};
	})();
	"""

	static let gestures = """
	(function () {
		var style = document.createElement('style');
		style.textContent =
			'body{-webkit-touch-callout:none;-webkit-user-select:none;user-select:none;touch-action:manipulation}' +
			'input,textarea{-webkit-user-select:text;user-select:text}' +
			// iOS zooms the page when a focused field is smaller than 16px,
			// and the game has no way to zoom back out.
			'#inputBox{font-size:16px !important}' +
			'@keyframes __motaPulse{0%,100%{opacity:1}50%{opacity:0.4}}';
		document.head.appendChild(style);

		// A tower is played with taps; pinch and double-tap zoom only get in
		// the way and can leave the canvas at the wrong scale.
		document.addEventListener('gesturestart', function (event) { event.preventDefault(); }, { passive: false });
		document.addEventListener('dblclick', function (event) { event.preventDefault(); }, { passive: false });

		// Defaults. Every one of them can be overridden from the editor; the
		// page reads `window.__motaEntry` at the moment of use, so a change
		// applies without reloading the game.
		var DEFAULT_HOLD_MS = 2500;
		var DEFAULT_TAP_GAP_MS = 900;
		var DEFAULT_TAPS_NEEDED = 3;
		var MOVE_PX = 60;
		var PAD = 20;
		var TAP_MAX_MS = 700;
		var TAP_SLOP_PX = 24;

		function config() {
			return window.__motaEntry || null;
		}

		function holdMs() {
			var c = config();
			return c && c.holdSeconds ? c.holdSeconds * 1000 : DEFAULT_HOLD_MS;
		}

		function tapGapMs() {
			var c = config();
			return c && c.tapGapSeconds ? c.tapGapSeconds * 1000 : DEFAULT_TAP_GAP_MS;
		}

		function tapsNeeded() {
			var c = config();
			return c && c.tapsNeeded ? c.tapsNeeded : DEFAULT_TAPS_NEEDED;
		}

		// The whole sequence has to fit in this window. It scales with the
		// configured pace, so a slow but still valid sequence is never cut
		// off halfway through.
		function armWindowMs() {
			return Math.max(4000, tapGapMs() * (tapsNeeded() + 2));
		}

		function regionRect(region) {
			if (!region) return null;
			var width = window.innerWidth;
			var height = window.innerHeight;
			if (!(region.width > 0 && region.height > 0)) return null;
			return {
				left: Math.round(region.x * width),
				top: Math.round(region.y * height),
				width: Math.round(region.width * width),
				height: Math.round(region.height * height)
			};
		}

		var holding = false;
		var startedAt = 0;
		var originX = 0;
		var originY = 0;
		var touches = 0;
		var fired = false;
		var acked = false;
		var bridgeError = '';

		var armed = false;
		var armUntil = 0;
		var tapCount = 0;
		var lastTapAt = 0;
		var tapActive = false;
		var tapStartedAt = 0;
		var tapOriginX = 0;
		var tapOriginY = 0;
		// A completed hold must not also click whatever sits underneath the
		// strip — on the start screen that spot is covered by the menu.
		var swallowRelease = false;

		window.__motaAck = function () { acked = true; };

		function post(message) {
			try { window.webkit.messageHandlers.mota.postMessage(message); } catch (error) {
				bridgeError = 'no bridge';
			}
		}

		// ---- visible probe ------------------------------------------------
		// Marks the two spots of the entry, plus a live read-out of what the
		// touch pipeline is doing, so a failure can be traced to either the
		// gesture or the native side. Hidden unless the setting is on.
		var hud = document.createElement('div');
		hud.style.cssText = 'position:fixed;left:0;top:0;width:100%;height:100%;pointer-events:none;z-index:2147483000;';
		hud.innerHTML =
			'<div id="__motaFrame" style="position:absolute;box-sizing:border-box;border:3px dashed #ff3b30;' +
				'background:rgba(255,59,48,0.18);border-radius:8px;display:none;animation:__motaPulse 1.6s infinite;">' +
				'<div id="__motaFill" style="position:absolute;left:0;top:0;height:100%;width:0%;' +
					'background:rgba(255,59,48,0.5);border-radius:4px;"></div>' +
			'</div>' +
			'<div id="__motaTag" style="position:absolute;padding:3px 8px;border-radius:6px;background:#ff3b30;' +
				'color:#fff;font:bold 13px -apple-system,sans-serif;white-space:nowrap;display:none;' +
				'box-shadow:0 2px 8px rgba(0,0,0,0.5);">长按这里 2.5 秒</div>' +
			'<div id="__motaTap" style="position:absolute;box-sizing:border-box;border:3px dashed #ff9500;' +
				'background:rgba(255,149,0,0.16);border-radius:8px;display:none;"></div>' +
			'<div id="__motaTapTag" style="position:absolute;padding:3px 8px;border-radius:6px;background:#ff9500;' +
				'color:#fff;font:bold 13px -apple-system,sans-serif;white-space:nowrap;display:none;' +
				'box-shadow:0 2px 8px rgba(0,0,0,0.5);">连点这里 3 次</div>' +
			'<div id="__motaStatus" style="position:fixed;left:50%;bottom:24px;transform:translateX(-50%);' +
				'padding:6px 12px;border-radius:10px;background:rgba(0,0,0,0.75);color:#fff;' +
				'font:12px -apple-system,sans-serif;white-space:nowrap;display:none;"></div>';
		document.body.appendChild(hud);

		var frame = document.getElementById('__motaFrame');
		var fill = document.getElementById('__motaFill');
		var tag = document.getElementById('__motaTag');
		var tapFrame = document.getElementById('__motaTap');
		var tapTag = document.getElementById('__motaTapTag');
		var status = document.getElementById('__motaStatus');

		// Off until the native side asks for it. Starting visible made the
		// marker flash on every launch, between the page loading and the
		// setting being applied.
		var markerOn = false;
		var lastRect = null;
		var lastTapRect = null;

		window.__motaMarker = function (on) {
			markerOn = !!on;
			if (markerOn) {
				lastRect = null;
				lastTapRect = null;
				status.style.display = 'block';
				return;
			}
			frame.style.display = 'none';
			tag.style.display = 'none';
			tapFrame.style.display = 'none';
			tapTag.style.display = 'none';
			status.style.display = 'none';
		};

		// Stage one target: one spot, identical on the loading screen and in
		// the game — the empty middle of the bottom toolbar, horizontally
		// centred. It sits below the map, so a press there can never be read
		// as a move.
		//
		// In game the toolbar is measurable, so its real centre is used.
		// While the game is still loading the toolbar is hidden, and the same
		// place is approximated from the viewport — on phones the two land
		// within a few pixels of each other.
		function target() {
			var custom = regionRect(config() && config().holdRegion);
			if (custom) return custom;

			var width = window.innerWidth;
			var height = window.innerHeight;

			var centreY = height * 0.73;
			var bar = document.getElementById('toolBar');
			if (bar) {
				var rect = bar.getBoundingClientRect();
				if (rect.height > 8 && window.getComputedStyle(bar).display !== 'none') {
					centreY = rect.top + rect.height / 2;
				}
			}

			var boxWidth = Math.min(120, Math.max(80, Math.round(width * 0.18)));
			var boxHeight = Math.min(86, Math.max(58, Math.round(width * 0.14)));

			return {
				left: Math.round((width - boxWidth) / 2),
				top: Math.round(centreY - boxHeight / 2),
				width: boxWidth,
				height: boxHeight
			};
		}

		// Stage two target: the bottom-left corner, below the toolbar and
		// clear of every control the game draws.
		function tapBox() {
			var custom = regionRect(config() && config().tapRegion);
			if (custom) return custom;

			var width = window.innerWidth;
			var height = window.innerHeight;
			return {
				left: 0,
				top: Math.round(height * 0.80),
				width: Math.round(Math.min(width * 0.36, 220)),
				height: Math.round(height * 0.20)
			};
		}

		function place(rect) {
			if (!markerOn) return rect;
			if (lastRect && Math.abs(rect.left - lastRect.left) < 0.5 &&
				Math.abs(rect.top - lastRect.top) < 0.5 &&
				Math.abs(rect.width - lastRect.width) < 0.5 &&
				Math.abs(rect.height - lastRect.height) < 0.5) {
				return rect;
			}
			lastRect = rect;
			frame.style.display = 'block';
			frame.style.left = (rect.left - 2) + 'px';
			frame.style.top = (rect.top - 2) + 'px';
			frame.style.width = (rect.width + 4) + 'px';
			frame.style.height = (rect.height + 4) + 'px';
			tag.style.display = 'block';
			tag.style.left = Math.max(6, rect.left) + 'px';
			tag.style.top = Math.max(6, rect.top - 28) + 'px';
			return rect;
		}

		function placeTap(rect) {
			if (!markerOn) return rect;
			if (lastTapRect && Math.abs(rect.width - lastTapRect.width) < 0.5 &&
				Math.abs(rect.height - lastTapRect.height) < 0.5) {
				return rect;
			}
			lastTapRect = rect;
			tapFrame.style.display = 'block';
			tapFrame.style.left = rect.left + 'px';
			tapFrame.style.top = rect.top + 'px';
			tapFrame.style.width = rect.width + 'px';
			tapFrame.style.height = rect.height + 'px';
			tapTag.style.display = 'block';
			tapTag.style.left = (rect.left + 8) + 'px';
			tapTag.style.top = (rect.top - 28) + 'px';
			return rect;
		}

		function inside(x, y, rect, pad) {
			var p = typeof pad === 'number' ? pad : PAD;
			return x >= rect.left - p && x <= rect.left + rect.width + p &&
			       y >= rect.top - p && y <= rect.top + rect.height + p;
		}

		// Stage one finished: the press was held long enough. Nothing changes
		// on screen; the native side answers with a haptic buzz, which is the
		// only cue that the entry is now waiting for the three taps.
		function arm() {
			armed = true;
			armUntil = Date.now() + armWindowMs();
			tapCount = 0;
			lastTapAt = 0;
			swallowRelease = true;
			post({ t: 'arm' });
		}

		// Ends an armed (or half-finished) sequence. After this the corner
		// ignores taps until the hold arms the entry again.
		function disarm() {
			armed = false;
			tapCount = 0;
			lastTapAt = 0;
			tapActive = false;
		}

		function registerTap() {
			var now = Date.now();
			// Anything irregular ends the sequence outright: a pause that is
			// too long, or running out of the window. The entry then has to
			// be armed again with a fresh hold, so a half-finished sequence
			// can never be completed by accident later on.
			if (!armed || now > armUntil) {
				disarm();
				return;
			}
			if (lastTapAt && now - lastTapAt > tapGapMs()) {
				disarm();
				return;
			}
			lastTapAt = now;
			tapCount++;
			if (tapCount >= tapsNeeded()) {
				disarm();
				fire();
			}
		}

		function fire() {
			fired = true;
			var bridge = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.mota;
			if (bridge) {
				try {
					bridge.postMessage({ t: 'unlock' });
					return;
				} catch (error) {
					bridgeError = String(error);
				}
			} else {
				bridgeError = 'no bridge';
			}
			// Fallback: a navigation the native side intercepts. Covers the
			// case where the message handler was never registered.
			try { window.location.href = 'mota://unlock'; } catch (error) {}
		}

		// Capture phase: both stages are measured on the document, so they do
		// not depend on any element keeping its listeners, and cannot be
		// swallowed by an overlay drawn on top of them.
		document.addEventListener('touchstart', function (event) {
			if (event.touches.length !== 1) {
				holding = false;
				return;
			}
			var touch = event.touches[0];

			// While armed, the corner belongs to the entry: the taps are
			// taken before the game sees them, so counting them never moves
			// the hero or opens a menu.
			//
			// A touch anywhere else breaks the sequence — three taps with a
			// detour in between are not a deliberate entry, and the whole
			// thing has to be started over.
			if (armed) {
				if (!inside(touch.clientX, touch.clientY, tapBox(), 14)) {
					disarm();
				} else {
					tapActive = true;
					tapStartedAt = Date.now();
					tapOriginX = touch.clientX;
					tapOriginY = touch.clientY;
					event.preventDefault();
					event.stopPropagation();
					return;
				}
			}

			var rect = target();
			if (!rect) return;
			place(rect);
			if (!inside(touch.clientX, touch.clientY, rect)) return;
			touches++;
			originX = touch.clientX;
			originY = touch.clientY;
			startedAt = Date.now();
			holding = true;
			fired = false;
			acked = false;
		}, true);

		document.addEventListener('touchmove', function (event) {
			var touch = event.touches[0];
			if (!touch) { holding = false; tapActive = false; return; }
			if (tapActive &&
				(Math.abs(touch.clientX - tapOriginX) > TAP_SLOP_PX ||
				 Math.abs(touch.clientY - tapOriginY) > TAP_SLOP_PX)) {
				// A drag is not a tap: the whole sequence starts over.
				disarm();
			}
			if (!holding) return;
			if (Math.abs(touch.clientX - originX) > MOVE_PX ||
			    Math.abs(touch.clientY - originY) > MOVE_PX) holding = false;
		}, true);

		document.addEventListener('touchend', function (event) {
			if (tapActive) {
				tapActive = false;
				event.preventDefault();
				event.stopPropagation();
				if (Date.now() - tapStartedAt <= TAP_MAX_MS) {
					registerTap();
				} else {
					// Held too long to be a tap.
					disarm();
				}
				return;
			}
			holding = false;
			if (swallowRelease) {
				swallowRelease = false;
				event.preventDefault();
				event.stopPropagation();
			}
		}, true);

		document.addEventListener('touchcancel', function () {
			holding = false;
			tapActive = false;
			swallowRelease = false;
		}, true);

		document.addEventListener('contextmenu', function (event) { event.preventDefault(); });

		function tick() {
			// Both stages are checked first: hiding the marker is a display
			// preference, not a switch for the hidden entry.
			if (holding && Date.now() - startedAt >= holdMs()) {
				holding = false;
				arm();
			}
			if (armed && Date.now() > armUntil) disarm();
			if (!markerOn) return;

			var rect = target();
			if (rect) {
				place(rect);
				var label = '长按这里 ' + (holdMs() / 1000).toFixed(1) + ' 秒';
				if (tag.textContent !== label) tag.textContent = label;
			} else {
				frame.style.display = 'none';
				tag.style.display = 'none';
			}
			placeTap(tapBox());

			var progress = 0;
			if (holding) {
				progress = Math.min(1, (Date.now() - startedAt) / holdMs());
			} else if (armed || fired) {
				progress = 1;
			}
			fill.style.width = (progress * 100).toFixed(1) + '%';

			var state;
			if (holding) {
				state = '按住 ' + (progress * holdMs() / 1000).toFixed(1) + 's';
			} else if (armed) {
				state = '已震动 · 连点 ' + tapCount + '/' + tapsNeeded();
			} else if (fired) {
				state = acked ? '已触发 · 原生已响应' : '已触发 · 等待原生';
			} else {
				state = '待长按';
			}
			status.textContent = '触摸 ' + touches + ' 次 · ' + state + (bridgeError ? ' · ' + bridgeError : '');
		}

		setInterval(tick, 120);
	})();
	"""
}
