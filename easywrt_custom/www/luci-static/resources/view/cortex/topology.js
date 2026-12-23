'use strict';
'require view';
'require dom';
'require poll';
'require ui';
'require cortex.data as data';

const ICON = {
	gw: '<rect x="2" y="13" width="20" height="7" rx="2"/><circle cx="6.5" cy="16.5" r="1"/><path d="M6 13V8M12 13V6M18 13V8M9 4a4.2 4.2 0 0 1 6 0"/>',
	radio: '<circle cx="12" cy="12" r="2"/><path d="M8.5 15.5a5 5 0 0 1 0-7M15.5 8.5a5 5 0 0 1 0 7M5.5 18.5a9 9 0 0 1 0-13M18.5 5.5a9 9 0 0 1 0 13"/>',
	phone: '<rect x="6" y="2" width="12" height="20" rx="2.5"/><path d="M11 18h2"/>',
	laptop: '<rect x="3" y="4" width="18" height="12" rx="1.5"/><path d="M1 19h22"/>',
	tv: '<rect x="2" y="4" width="20" height="13" rx="1.5"/><path d="M8 20h8M12 17v3"/>',
	unknown: '<rect x="3" y="5" width="18" height="14" rx="2"/><path d="M8 12h.01M12 12h.01M16 12h.01"/>',
	isp: '<circle cx="12" cy="12" r="9"/><path d="M3.6 9h16.8M3.6 15h16.8M12 3a14.5 14.5 0 0 1 0 18M12 3a14.5 14.5 0 0 0 0 18"/>'
};

function guessIcon(label) {
	const s = (label || '').toLowerCase();
	if (/iphone|android|pixel|oneplus|oppo|poco|moto|redmi|samsung|phone|galaxy|vivo|iqoo|realme/.test(s)) return ICON.phone;
	if (/macbook|mac\b|imac|laptop|thinkpad|dell|hp|lenovo|asus|windows|pc\b|desktop/.test(s)) return ICON.laptop;
	if (/tv\b|chromecast|fire\s*tv|roku|bravia|shield|appletv|tcl/.test(s)) return ICON.tv;
	return ICON.unknown;
}

function esc(s) {
	return String(s == null ? '' : s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}

function mbps(bps) {
	const m = (bps || 0) / 1e6;
	return m >= 100 ? Math.round(m) : m >= 10 ? m.toFixed(1) : m >= 0.05 ? m.toFixed(1) : '0';
}

function guessBrand(label, md) {
	const s = ((label || '') + ' ' + ((md && (md.m || md.md || md.n || md.mf)) || '')).toLowerCase();
	if (/iphone|ipad|macbook|mac\b|imac|apple/.test(s)) return 'apple';
	if (/oneplus/.test(s)) return 'oneplus';
	if (/oppo|poco|redmi|xiaomi|samsung|galaxy|pixel|android|vivo|iqoo|realme|moto/.test(s)) return 'android';
	if (/tcl/.test(s)) return 'tcl';
	if (/tp-?link/.test(s)) return 'tplink';
	if (/windows|thinkpad|dell|hp\b|lenovo|asus/.test(s)) return 'windows';
	return null;
}

function brandGlyph(brand, fallbackInner) {
	const B = window.ND_BRAND || {};
	const x = brand && B[brand];
	if (x) {
		if (x.img) return `<image href="${x.img}" width="20" height="20"/>`;
		if (x.p) return `<svg width="20" height="20" viewBox="0 0 24 24"><path d="${x.p}" style="fill:${x.c || '#94a3b8'}"/></svg>`;
	}
	return `<svg width="20" height="20" viewBox="0 0 24 24" class="li">${fallbackInner}</svg>`;
}

function loadLookoutIcons() {
	if (window.ND_BRAND) return Promise.resolve();
	return new Promise((resolve) => {
		const s = document.createElement('script');
		s.src = '/luci-static/easywrt/lookout-icons.js';
		s.onload = () => resolve();
		s.onerror = () => resolve();
		document.head.appendChild(s);
	});
}

function prettyName(d) {
	let n = (d.md && d.md.n) || d.name || '';
	if (n) {
		n = n.replace(/^(MacBook)(Pro|Air)/i, '$1 $2').replace(/^(iPhone|iPad|iMac)(?=[A-Z0-9])/, '$1 ').replace(/[-_]+/g, ' ').trim();
		return n;
	}
	return 'Device ' + (d.mac || '').slice(-8);
}

function injectStyles() {
	if (document.getElementById('ew-lk-topo-css')) return;
	const st = document.createElement('style');
	st.id = 'ew-lk-topo-css';
	st.textContent = `
		body.u-ew-topo{--u-side-w:0px !important}
		body.u-ew-topo #u-side{display:none !important;width:0 !important;visibility:hidden !important}
		body.u-ew-topo #u-main{margin-left:var(--u-rail-w,0px) !important}
		@media (max-width:900px){body.u-ew-topo #u-main{margin-left:0 !important}}
		.lk-wrap{padding:16px 20px;background:var(--bg-card,#11161d);border:1px solid var(--border,#26303d);border-radius:14px;overflow-x:hidden;margin-top:12px;box-sizing:border-box;width:100%}
		.lk-bar{display:flex;align-items:center;justify-content:space-between;gap:12px;flex-wrap:wrap;margin-bottom:10px}
		.lk-title{font-size:15px;font-weight:700;color:var(--text-primary,#f1f5f9);line-height:1.3}
		.lk-legend{display:flex;align-items:center;gap:10px 14px;flex-wrap:wrap;font-size:12px;color:var(--text-muted,#8b98a8)}
		.lk-legend-items{display:flex;align-items:center;gap:10px 14px;flex-wrap:wrap}
		.lk-legend i{display:inline-block;width:16px;height:0;border-top:2px dashed;vertical-align:middle;margin-right:5px}
		.lk-legend i.f5{border-color:#3b82f6}.lk-legend i.f24{border-color:#06b6d4}.lk-legend i.fhot{border-color:#f59e0b}
		.lk-tabs{display:inline-flex;background:rgba(255,255,255,.04);border:1px solid var(--border,#2a3545);border-radius:10px;padding:3px;gap:3px}
		.lk-tabs button{border:0;background:transparent;color:var(--text-muted,#9aa7b8);font-size:12px;font-weight:600;padding:5px 12px;border-radius:7px;cursor:pointer;white-space:nowrap}
		.lk-tabs button.on{background:#3b82f6;color:#fff}
		.lk-status{font-size:12px;color:var(--text-muted,#8b98a8);margin-top:2px}
		#lk-topo-box{width:100%;overflow-x:hidden}
		svg.lk-topo{display:block;margin:0 auto;width:100%;height:auto;max-width:100%}
		.lk-link{fill:none;stroke:rgba(148,163,184,.28);stroke-width:1.4}
		.lk-flow{fill:none;stroke-width:2.2;stroke-linecap:round;stroke-dasharray:2 10;animation:lkDash linear infinite}
		.lk-flow.f5{stroke:#3b82f6}.lk-flow.f24{stroke:#06b6d4}.lk-flow.fhot{stroke:#f59e0b;stroke-width:2.6}
		@keyframes lkDash{to{stroke-dashoffset:-48}}
		.lk-node rect{fill:#18202c;stroke:#2c394b;stroke-width:1.2}
		.lk-node.me rect{stroke:#3b82f6;stroke-width:2}
		.lk-node .nt{fill:#f1f5f9;stroke:none;font-size:12px;font-family:inherit;font-weight:600}
		.lk-node .ns{fill:#94a3b8;stroke:none;font-size:10.5px;font-family:inherit}
		.lk-node .chev{fill:none;stroke:#64748b;stroke-width:1.8;stroke-linecap:round;stroke-linejoin:round}
		.lk-node svg.li{fill:none;stroke:#94a3b8;stroke-width:1.8;stroke-linecap:round;stroke-linejoin:round}
		.lk-node[data-dev]{cursor:pointer;-webkit-tap-highlight-color:transparent}
		.lk-node[data-dev]:hover rect,.lk-node[data-dev]:active rect{stroke:#3b82f6}
		@media (max-width:640px){
			.lk-wrap{padding:12px 10px;border-radius:12px;margin-top:8px}
			.lk-bar{flex-direction:column;align-items:stretch;gap:8px;margin-bottom:10px}
			.lk-title{font-size:14px}
			.lk-status{font-size:11.5px}
			.lk-legend{flex-direction:column;align-items:stretch;gap:8px;font-size:11px}
			.lk-legend-items{justify-content:flex-start}
			.lk-tabs{display:flex;width:100%}
			.lk-tabs button{flex:1;text-align:center;padding:7px 10px;font-size:12px}
			.lk-node .nt{font-size:12.5px}
			.lk-node .ns{font-size:11px}
		}
		@media (prefers-reduced-motion:reduce){.lk-flow{animation:none}}
	`;
	document.head.appendChild(st);
}

const SVG_NS = 'http://www.w3.org/2000/svg';
function makeSvgRoot() {
	const el = document.createElementNS(SVG_NS, 'svg');
	el.setAttribute('id', 'lk-topo-svg');
	el.setAttribute('class', 'lk-topo');
	el.setAttribute('xmlns', SVG_NS);
	return el;
}

return view.extend({
	load() {
		return Promise.all([ data.useStyles(), loadLookoutIcons() ]);
	},

	render() {
		document.body.classList.add('u-ew-topo');
		injectStyles();
		this.prev = null;
		this.rates = { wanDown: 0, wanUp: 0, dev: {} };
		this.lastData = null;

		const container = E('div', { 'class': 'lk-wrap' }, [
			E('div', { 'class': 'lk-bar' }, [
				E('div', {}, [
					E('div', { 'class': 'lk-title' }, [ _('Moving dots show live traffic. Select a device for details.') ]),
					E('div', { 'class': 'lk-status', 'id': 'lk-topo-status' }, [ _('Sampling live traffic…') ])
				]),
				E('div', { 'class': 'lk-legend' }, [
					E('div', { 'class': 'lk-legend-items' }, [
						E('span', {}, [ E('i', { 'class': 'f5' }), _('5 GHz') ]),
						E('span', {}, [ E('i', { 'class': 'f24' }), _('2.4 GHz') ]),
						E('span', {}, [ E('i', { 'class': 'fhot' }), _('> 50 Mbps') ])
					]),
					E('div', { 'class': 'lk-tabs' }, [
						E('button', { 'class': 'on', 'type': 'button' }, [ _('Live Flow') ]),
						E('button', { 'type': 'button', 'click': () => { window.open(window.location.protocol + '//' + window.location.hostname + ':8080/', '_blank'); } }, [ _('Full Lookout ↗') ])
					])
				])
			]),
			E('div', { 'id': 'lk-topo-box' }, [
				makeSvgRoot()
			])
		]);

		const tick = () => {
			if (!container.isConnected || document.hidden) return;
			fetch('/cgi-bin/ew-topo', { cache: 'no-store' })
				.then((r) => r.json())
				.then((d) => {
					const now = performance.now() / 1000;
					if (this.prev && now > this.prev.t) {
						const dt = now - this.prev.t;
						const wRx = d.wan.rx >= this.prev.wan.rx ? (d.wan.rx - this.prev.wan.rx) * 8 / dt : 0;
						const wTx = d.wan.tx >= this.prev.wan.tx ? (d.wan.tx - this.prev.wan.tx) * 8 / dt : 0;
						const devRates = {};
						for (const x of d.devices || []) {
							const p = this.prev.dev[x.mac];
							if (p) {
								// From AP perspective: station tx bytes = router RX (upload from device); AP tx bytes = download to device
								const down = x.txb >= p.txb ? (x.txb - p.txb) * 8 / dt : 0;
								const up = x.rxb >= p.rxb ? (x.rxb - p.rxb) * 8 / dt : 0;
								devRates[x.mac] = { down, up, total: down + up };
							}
						}
						this.rates = { wanDown: wRx, wanUp: wTx, dev: devRates };
					}
					const prevDevs = {};
					for (const x of d.devices || []) prevDevs[x.mac] = { rxb: x.rxb, txb: x.txb };
					this.prev = { t: now, wan: { rx: d.wan.rx, tx: d.wan.tx }, dev: prevDevs };
					this.lastData = d;
					this.drawTopo(d);
				})
				.catch(() => {
					const s = document.getElementById('lk-topo-status');
					if (s) s.textContent = _('Reconnecting live flow…');
				});
		};

		window.setTimeout(tick, 0);
		poll.add(tick, 2);
		if (this._onResize) window.removeEventListener('resize', this._onResize);
		this._onResize = () => { if (this.lastData) this.drawTopo(this.lastData); };
		window.addEventListener('resize', this._onResize);

		return container;
	},

	drawTopo(D) {
		const box = document.getElementById('lk-topo-box');
		const svg = document.getElementById('lk-topo-svg');
		const stEl = document.getElementById('lk-topo-status');
		if (!box || !svg) return;

		const rawW = Math.floor(box.clientWidth || box.parentElement && box.parentElement.clientWidth || window.innerWidth - 40 || 960);
		const cw = Math.max(240, rawW);
		const isMobile = cw < 640;
		const NH = isMobile ? 54 : 46, RW = 186, G = isMobile ? 14 : 20, RG = isMobile ? 8 : 10, BUS = isMobile ? 16 : 24, R = 7;
		let NW = 214;
		const now = performance.now() / 1000;

		const devs = (D.devices || []).map((d) => {
			const r = this.rates.dev[d.mac] || { down: 0, up: 0, total: 0 };
			return Object.assign({}, d, {
				_label: prettyName(d),
				_down: r.down,
				_up: r.up,
				_t: r.total,
				me: d.ip && d.ip === D.you
			});
		});

		const byName = (a, b) => a._label.localeCompare(b._label) || a.mac.localeCompare(b.mac);
		const groups = [ [ '5', 'f5' ], [ '2.4', 'f24' ] ].map(([ b, cls ]) => ({
			label: b + ' GHz radio',
			cls,
			r: (D.radios || []).find((x) => String(x.band) === b),
			list: devs.filter((d) => String(d.band) === b).sort(byName)
		})).filter((g) => g.r || g.list.length);

		if (stEl) {
			stEl.textContent = `Live · ↓ ${mbps(this.rates.wanDown)} Mbps  ↑ ${mbps(this.rates.wanUp)} Mbps · ${devs.length} online`;
		}

		let links = '', out = '';
		const gsvg = (inner) => `<svg width="20" height="20" viewBox="0 0 24 24" class="li">${inner}</svg>`;
		const node = (x, y, w, label, sub, glyph, mac, isMe) => {
			const h = NH;
			const gy = Math.round((h - 20) / 2);
			const textRight = mac && isMobile ? 26 : 10;
			const textW = Math.max(40, w - 40 - textRight);
			const y1 = Math.round(h / 2) - 4;
			const y2 = Math.round(h / 2) + 12;
			const chev = mac && isMobile ? `<path class="chev" d="M${w - 16} ${Math.round(h / 2) - 4} L${w - 11} ${Math.round(h / 2)} L${w - 16} ${Math.round(h / 2) + 4}"/>` : '';
			return `
			<g class="lk-node${isMe ? ' me' : ''}" ${mac ? `data-dev="${esc(mac)}" role="button" tabindex="0"` : ''} transform="translate(${x} ${y})">
				<title>${esc(label + (sub ? ' · ' + sub : ''))}</title>
				<rect x=".5" y=".5" width="${w - 1}" height="${h - 1}" rx="10"/>
				<g transform="translate(11 ${gy})">${glyph}</g>
				<svg x="40" width="${textW}" height="${h}">
					<text y="${y1}" class="nt">${esc(label)}</text>
					<text y="${y2}" class="ns">${esc(sub)}</text>
				</svg>
				${chev}
			</g>`;
		};
		const rp = (pts) => {
			let d = `M${pts[0][0]} ${pts[0][1]}`;
			for (let i = 1; i < pts.length - 1; i++) {
				const [ x0, y0 ] = pts[i - 1], [ x1, y1 ] = pts[i], [ x2, y2 ] = pts[i + 1];
				const a = Math.hypot(x1 - x0, y1 - y0), b = Math.hypot(x2 - x1, y2 - y1), q = Math.min(R, a / 2, b / 2);
				if (q > 0) d += ` L${x1 - (x1 - x0) / a * q} ${y1 - (y1 - y0) / a * q} Q${x1} ${y1} ${x1 + (x2 - x1) / b * q} ${y1 + (y2 - y1) / b * q}`;
			}
			const l = pts[pts.length - 1];
			return d + ` L${l[0]} ${l[1]}`;
		};
		// Exact Lookout speed curve: idle (<=20kbps) shows NO dots; heavy devices race!
		const link = (p, bps, cls) => {
			const sp = bps > 50e6 ? 0.45 : bps > 5e6 ? 0.9 : bps > 2e5 ? 1.8 : bps > 2e4 ? 3.5 : 0;
			links += `<path class="lk-link" d="${p}"/>${sp ? `<path class="lk-flow ${cls}" d="${p}" style="animation-duration:${sp}s;animation-delay:-${(now % sp).toFixed(3)}s"/>` : ''}`;
		};
		const block = (g, bx, top, cols, dropX) => {
			const unit = NW + G, n = g.list.length, busY = top + BUS / 2, tx = (c) => bx + G / 2 + c * unit, used = Math.min(cols, n);
			if (!n) return top + RG;
			link(rp([ [ dropX, top ], [ dropX, busY ], ...(dropX === tx(0) ? [] : [ [ tx(0), busY ] ]) ]), g.bps, g.cls);
			if (used > 1 || dropX > tx(0)) links += `<path class="lk-link" d="M${tx(0)} ${busY} H${Math.max(dropX, tx(used - 1))}"/>`;
			g.list.forEach((d, i) => {
				const row = Math.floor(i / cols), c = i % cols, y = top + BUS + row * (NH + RG), yc = y + NH / 2;
				link(rp([ [ tx(c), row ? yc - NH - RG - R : busY ], [ tx(c), yc ], [ tx(c) + G / 2, yc ] ]), d._t, d._down > 50e6 ? 'fhot' : g.cls);
				const devSub = `${d.sig ? d.sig + ' dBm · ' : ''}↓ ${mbps(d._down)} Mbps${d._up > 5e4 ? ' · ↑ ' + mbps(d._up) : ''}`;
				out += node(
					tx(c) + G / 2, y, NW,
					d._label + (d.me ? ' (you)' : ''),
					devSub,
					brandGlyph(guessBrand(d._label, d.md), guessIcon(d._label)),
					d.mac, d.me
				);
			});
			return top + BUS + Math.ceil(n / cols) * (NH + RG);
		};

		groups.forEach((g) => { g.bps = g.list.reduce((s, d) => s + d._t, 0); });
		const ispName = (D.wan && D.wan.isp && D.wan.isp.name) || 'Internet';
		const ispIcon = (D.wan && D.wan.isp && D.wan.isp.icon) || 'isp';
		const ispGlyph = brandGlyph(ispIcon, ICON.isp);
		const rsub = (g) => g.r ? `Ch. ${g.r.channel}, ${g.r.width} MHz · ${g.list.length} online` : `${g.list.length} online`;
		const GAP = 26, unit = NW + G, maxCols = Math.floor((cw - G / 2 - GAP * (groups.length - 1)) / unit);
		let hgt;
		if (!isMobile && groups.length && maxCols >= groups.length) {
			groups.forEach((g) => { g.cols = 1; });
			for (let left = maxCols - groups.length; left > 0; left--) {
				const g = groups.filter((x) => x.cols < x.list.length).sort((a, b) => Math.ceil(b.list.length / b.cols) - Math.ceil(a.list.length / a.cols))[0];
				if (!g) break;
				g.cols++;
			}
			const total = groups.reduce((s, g) => s + g.cols * unit, 0) + GAP * (groups.length - 1), TW = 232, cx = Math.round(cw / 2);
			let bx = Math.max(0, Math.round((cw - total - G / 2) / 2));
			out += node(cx - TW / 2, 1, TW, ispName, D.wan.ip || '', ispGlyph);
			out += node(cx - TW / 2, NH + 29, TW, D.router.model || 'Router', `${D.router.lan_ip || ''}, ${devs.length} online`, gsvg(ICON.gw));
			link(`M${cx} ${NH + 1} V${NH + 29}`, this.rates.wanDown + this.rates.wanUp, 'f5');
			const gy = 2 * NH + 29, ry = gy + 52;
			hgt = ry + NH;
			groups.forEach((g) => {
				const rcx = Math.round(bx + G + (g.cols * unit - G) / 2), my = (gy + ry) / 2;
				link(`M${cx} ${gy} C${cx} ${my + 8}, ${rcx} ${my - 8}, ${rcx} ${ry}`, g.bps, g.cls);
				out += node(rcx - RW / 2, ry, RW, g.label, rsub(g), gsvg(ICON.radio));
				hgt = Math.max(hgt, block(g, bx, ry + NH, g.cols, rcx));
				bx += g.cols * unit + GAP;
			});
		} else {
			// Clean mobile/narrow vertical tree: full-width top nodes, crisp left bus line, zero overflow
			const topW = cw - 2;
			const radioX = 18;
			const radioW = Math.max(140, cw - radioX - 2);
			const devX = 32;
			const devW = Math.max(120, cw - devX - 2);
			const trunkX = 9;
			const devBusX = 25;

			out += node(1, 1, topW, ispName, D.wan.ip || '', ispGlyph);
			out += node(1, NH + 18, topW, D.router.model || 'Router', `${D.router.lan_ip || ''} · ${devs.length} online`, gsvg(ICON.gw));
			link(`M${Math.round(cw / 2)} ${NH + 1} V${NH + 18}`, this.rates.wanDown + this.rates.wanUp, 'f5');

			let y = 2 * NH + 18;
			let prevY = y;
			hgt = y + 10;
			groups.forEach((g, i) => {
				const rTop = i ? hgt + 6 : y + 14;
				const rMidY = rTop + NH / 2;
				link(rp([ [ trunkX, i ? prevY : y ], [ trunkX, rMidY ], [ radioX, rMidY ] ]), g.bps, g.cls);
				prevY = rMidY;
				out += node(radioX, rTop, radioW, g.label, rsub(g), gsvg(ICON.radio));
				let cy = rTop + NH + 8;
				if (g.list.length) {
					g.list.forEach((d, j) => {
						const dMidY = cy + NH / 2;
						link(rp([ [ devBusX, j ? cy - 8 - NH / 2 : rTop + NH ], [ devBusX, dMidY ], [ devX, dMidY ] ]), d._t, d._down > 50e6 ? 'fhot' : g.cls);
						const devSub = `${d.sig ? d.sig + ' dBm · ' : ''}↓ ${mbps(d._down)} Mbps${d._up > 5e4 ? ' · ↑ ' + mbps(d._up) : ''}`;
						out += node(
							devX, cy, devW,
							d._label + (d.me ? ' (you)' : ''),
							devSub,
							brandGlyph(guessBrand(d._label, d.md), guessIcon(d._label)),
							d.mac, d.me
						);
						cy += NH + 8;
					});
				}
				hgt = cy;
			});
		}

		hgt = Math.ceil(Math.max(hgt, NH + 10) + 6);
		svg.setAttribute('viewBox', `0 0 ${cw} ${hgt}`);
		svg.setAttribute('width', cw);
		svg.setAttribute('height', hgt);
		svg.innerHTML = `<g>${links}</g><g>${out}</g>`;

		svg.querySelectorAll('.lk-node[data-dev]').forEach((el) => {
			el.addEventListener('click', () => {
				window.location.href = L.url('admin/clients') + '#client=' + encodeURIComponent(el.getAttribute('data-dev'));
			});
		});
	},

	handleSaveApply: null,
	handleSave: null,
	handleReset: null
});
