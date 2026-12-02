//
//  MotaScripts.swift
//  Application
//
//  JavaScript injected into the disguised game.
//
//  1. `storage` replaces the engine's localforage backend with an in-memory
//     copy of the native store (see MotaStorage) and writes through to Swift.
//  2. `gestures` adds the hidden entry: a 2.5 s press on the floor badge.
//     The status bar is display-only, so the press can never be mistaken for
//     a game action, and there is no visible control to give it away.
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

		var HOLD_MS = 2500;
		// A finger resting on the glass drifts. Cancelling after a few pixels
		// made the press almost impossible to complete, so only a real drag
		// (a swipe across the screen) aborts it.
		var MOVE_PX = 60;
		var PAD = 20;

		var holding = false;
		var startedAt = 0;
		var originX = 0;
		var originY = 0;
		var touches = 0;
		var fired = false;
		var acked = false;
		var bridgeError = '';

		window.__motaAck = function () { acked = true; };

		// ---- visible probe ------------------------------------------------
		// Marks the exact strip that has to be pressed, plus a live read-out
		// of what the touch pipeline is doing, so a failure can be traced to
		// either the gesture or the native side.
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
			'<div id="__motaStatus" style="position:fixed;left:50%;bottom:24px;transform:translateX(-50%);' +
				'padding:6px 12px;border-radius:10px;background:rgba(0,0,0,0.75);color:#fff;' +
				'font:12px -apple-system,sans-serif;white-space:nowrap;"></div>';
		document.body.appendChild(hud);

		var frame = document.getElementById('__motaFrame');
		var fill = document.getElementById('__motaFill');
		var tag = document.getElementById('__motaTag');
		var status = document.getElementById('__motaStatus');

		var markerOn = true;
		window.__motaMarker = function (on) {
			markerOn = !!on;
			if (markerOn) {
				lastRect = null;
				status.style.display = 'block';
			} else {
				frame.style.display = 'none';
				tag.style.display = 'none';
				status.style.display = 'none';
			}
		};

		function isVisible(element) {
			if (!element) return false;
			var rect = element.getBoundingClientRect();
			if (rect.width < 8 || rect.height < 8) return false;
			var computed = window.getComputedStyle(element);
			if (computed.display === 'none' || computed.visibility === 'hidden') return false;
			return true;
		}

		function rectOf(element) {
			var rect = element.getBoundingClientRect();
			return { left: rect.left, top: rect.top, width: rect.width, height: rect.height };
		}

		// The tower paints its status bar onto the game canvas; the matching
		// DOM nodes measure 0×0, so the badge can never be pressed as an
		// element. It is located geometrically instead: the canvas draws the
		// strip above the map, at 32 px per row plus 9 px of padding, scaled by
		// however much the map canvas is being displayed at.
		function gameRect() {
			var draw = document.getElementById('gameDraw');
			if (!draw) return null;
			var rect = draw.getBoundingClientRect();
			if (rect.width < 60 || rect.height < 60) return null;

			var rows = 3;
			try {
				if (window.core && core.values && core.values.statusCanvasRowsOnMobile) {
					rows = core.values.statusCanvasRowsOnMobile;
				}
			} catch (error) {}

			var scale = 1;
			var canvas = document.getElementById('data');
			if (canvas && canvas.width > 0) scale = rect.width / canvas.width;

			var statusHeight = (32 * rows + 9) * scale;
			if (!(statusHeight > 40 && statusHeight < rect.height * 0.5)) {
				statusHeight = rect.width * 0.3;
			}

			return {
				left: rect.left,
				top: rect.top - statusHeight,
				width: rect.width / 3,
				height: statusHeight * 0.6
			};
		}

		// In game: the floor cell. On the start screen: the title, which is
		// stretched edge to edge by the layout, so only its middle is marked.
		function target() {
			var panel = document.getElementById('startPanel');
			if (isVisible(panel)) {
				var logo = document.getElementById('startLogo');
				if (isVisible(logo)) {
					var l = rectOf(logo);
					return {
						left: l.left + l.width * 0.15,
						top: l.top,
						width: l.width * 0.7,
						height: Math.max(56, l.height)
					};
				}
				var background = document.getElementById('startBackground');
				if (isVisible(background)) {
					var rect = rectOf(background);
					return {
						left: rect.left + rect.width * 0.2,
						top: rect.top + rect.height * 0.1,
						width: rect.width * 0.6,
						height: Math.min(120, rect.height * 0.18)
					};
				}
				var panelRect = rectOf(panel);
				return {
					left: panelRect.left + panelRect.width * 0.15,
					top: panelRect.top + panelRect.height * 0.06,
					width: panelRect.width * 0.7,
					height: Math.min(120, panelRect.height * 0.14)
				};
			}
			return gameRect();
		}

		var lastRect = null;

		function place(rect) {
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

		function inside(x, y, rect) {
			return x >= rect.left - PAD && x <= rect.left + rect.width + PAD &&
			       y >= rect.top - PAD && y <= rect.top + rect.height + PAD;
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

		// Capture phase: the press is measured on the document, so it does not
		// depend on the badge keeping its listeners, and cannot be swallowed by
		// an overlay drawn on top of it.
		document.addEventListener('touchstart', function (event) {
			if (event.touches.length !== 1) { holding = false; return; }
			var rect = target();
			if (!rect) return;
			place(rect);
			var touch = event.touches[0];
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
			if (!holding) return;
			var touch = event.touches[0];
			if (!touch) { holding = false; return; }
			if (Math.abs(touch.clientX - originX) > MOVE_PX ||
			    Math.abs(touch.clientY - originY) > MOVE_PX) holding = false;
		}, true);

		function endPress() { holding = false; }
		document.addEventListener('touchend', endPress, true);
		document.addEventListener('touchcancel', endPress, true);
		document.addEventListener('contextmenu', function (event) { event.preventDefault(); });

		function tick() {
			// The press is checked first: hiding the marker is a display
			// preference, not a switch for the hidden entry.
			if (holding && Date.now() - startedAt >= HOLD_MS) {
				holding = false;
				fire();
			}
			if (!markerOn) return;

			var rect = target();
			if (rect) {
				place(rect);
			} else {
				frame.style.display = 'none';
				tag.style.display = 'none';
			}

			var progress = 0;
			if (holding) {
				progress = Math.min(1, (Date.now() - startedAt) / HOLD_MS);
			} else if (fired) {
				progress = 1;
			}
			fill.style.width = (progress * 100).toFixed(1) + '%';

			var state;
			if (holding) {
				state = '按住 ' + (progress * HOLD_MS / 1000).toFixed(1) + 's';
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
