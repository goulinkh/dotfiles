(() => {
  const issues = [];
  const doc = document.documentElement;

  if (doc.scrollWidth > doc.clientWidth + 1) {
    issues.push({ kind: "page-x-overflow", scrollW: doc.scrollWidth, clientW: doc.clientWidth });
  }

  // Check HTML nodes/labels for accidental horizontal clipping (ignore intentional scrollers)
  for (const el of document.querySelectorAll("[data-node], .op, .op-body, .op-title, .op-sub, .result, .actor-pill, .db-origin")) {
    const cs = getComputedStyle(el);
    if (cs.overflowX === "auto" || cs.overflowX === "scroll") continue;
    if (el.scrollWidth > el.clientWidth + 1) {
      issues.push({
        kind: "html-overflow",
        cls: el.className || el.tagName,
        text: el.textContent.trim().slice(0, 48),
        overPx: Math.round(el.scrollWidth - el.clientWidth),
      });
    }
  }

  // Check pairwise overlaps among [data-node] HTML elements (ignoring ancestor/descendant)
  const nodes = [...document.querySelectorAll("[data-node]")].map((el) => ({
    el,
    id: el.dataset.node,
    b: el.getBoundingClientRect(),
  }));
  for (let i = 0; i < nodes.length; i++) {
    for (let j = i + 1; j < nodes.length; j++) {
      if (nodes[i].el.contains(nodes[j].el) || nodes[j].el.contains(nodes[i].el)) continue;
      const a = nodes[i].b, b = nodes[j].b;
      if (a.left < b.right - 1 && a.right > b.left + 1 && a.top < b.bottom - 1 && a.bottom > b.top + 1) {
        issues.push({ kind: "node-overlap", a: nodes[i].id, b: nodes[j].id });
      }
    }
  }

  // Check inline SVGs for text collisions and box overflows
  const overlap = (a, b, pad = 0) =>
    a.left < b.right - pad && a.right > b.left + pad && a.top < b.bottom - pad && a.bottom > b.top + pad;

  document.querySelectorAll("svg").forEach((svg, si) => {
    const rects = [...svg.querySelectorAll("rect")]
      .map((r) => ({
        cls: r.getAttribute("class") || "",
        b: r.getBoundingClientRect(),
        isBoundary: (r.getAttribute("class") || "").includes("boundary"),
      }))
      .filter((r) => r.b.width > 20 && r.b.height > 20 && !r.isBoundary);

    const texts = [...svg.querySelectorAll("text")]
      .filter((t) => !t.hasAttribute("data-badge"))
      .map((t) => ({ txt: t.textContent.trim(), b: t.getBoundingClientRect() }))
      .filter((t) => t.txt && t.b.width > 0);

    for (let i = 0; i < texts.length; i++) {
      for (let j = i + 1; j < texts.length; j++) {
        if (overlap(texts[i].b, texts[j].b, 1)) {
          issues.push({ svg: si, kind: "svg-text-overlap", a: texts[i].txt, b: texts[j].txt });
        }
      }
    }

    for (const t of texts) {
      const host = rects.find(
        (r) => t.b.left >= r.b.left - 2 && t.b.left <= r.b.right && t.b.top >= r.b.top - 2 && t.b.bottom <= r.b.bottom + 2
      );
      if (host && t.b.right > host.b.right - 4) {
        issues.push({ svg: si, kind: "svg-text-overflow", text: t.txt, overPx: Math.round(t.b.right - host.b.right + 4) });
      }
      for (const r of rects) {
        const inside = t.b.left >= r.b.left - 1 && t.b.right <= r.b.right + 1 && t.b.top >= r.b.top - 1 && t.b.bottom <= r.b.bottom + 1;
        const isOwnOverflow = r === host;
        if (!inside && !isOwnOverflow && overlap(t.b, r.b, 1)) {
          issues.push({ svg: si, kind: "svg-text-hits-box", text: t.txt, rectCls: r.cls });
        }
      }
    }
  });

  return {
    count: issues.length,
    issues,
    viewport: { cw: doc.clientWidth, ch: doc.clientHeight, sh: doc.scrollHeight },
  };
})()
