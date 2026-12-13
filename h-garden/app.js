const LOOP_STAGES = {
  sense: {
    title: "01 · SENSE — Soil & Microclimate Monitoring",
    status: "Always On",
    badgeClass: "badge-confirmed",
    body: "Field sensors continuously measure soil moisture and surrounding microclimate conditions so you always know what your crops are experiencing."
  },
  capture: {
    title: "02 · CAPTURE — Automated Crop Imaging",
    status: "Hands-Free",
    badgeClass: "badge-confirmed",
    body: "An on-site camera unit automatically captures clear photos of your crops throughout the day without manual effort."
  },
  analyse: {
    title: "03 · ANALYSE — AI Plant-Health Vision",
    status: "38+ Plant Classes",
    badgeClass: "badge-proposed",
    body: "Our computer-vision model inspects each crop image to detect healthy growth or early signs of plant disease before it spreads."
  },
  recommend: {
    title: "04 · RECOMMEND — Practical Farm Guidance",
    status: "Actionable Insights",
    badgeClass: "badge-confirmed",
    body: "Combines live soil readings with AI image results to give you clear, timely recommendations tailored to your farm."
  },
  act: {
    title: "05 · ACT — Smart Automated Irrigation",
    status: "Water-Efficient",
    badgeClass: "badge-confirmed",
    body: "When crops need water, the system triggers irrigation automatically—delivering the right amount of moisture while conserving water."
  }
};

const SYSTEM_ITEMS = [
  {
    name: "Smart Crop Camera",
    category: "field",
    badge: "Field Hardware",
    badgeClass: "badge-confirmed",
    note: "ESP32-CAM unit that captures automated crop photos and sends them for instant health analysis."
  },
  {
    name: "Soil & Microclimate Sensors",
    category: "field",
    badge: "Field Hardware",
    badgeClass: "badge-confirmed",
    note: "Tracks soil moisture and ambient growing conditions directly in the root and canopy zone."
  },
  {
    name: "AI Disease Detection",
    category: "intelligence",
    badge: "AI & Cloud",
    badgeClass: "badge-proposed",
    note: "ONNX-powered plant-health model trained to recognize healthy leaves and common crop diseases."
  },
  {
    name: "Cloud Inference Service",
    category: "intelligence",
    badge: "AI & Cloud",
    badgeClass: "badge-proposed",
    note: "Fast backend service that processes incoming crop images and returns actionable health insights."
  },
  {
    name: "Automated Irrigation Control",
    category: "control",
    badge: "Control & Water",
    badgeClass: "badge-confirmed",
    note: "Dedicated controller unit that manages watering schedules and responds to live soil-moisture levels."
  },
  {
    name: "Farmer Monitoring Dashboard",
    category: "control",
    badge: "Control & Water",
    badgeClass: "badge-confirmed",
    note: "Simple mobile and web visibility into crop status, sensor readings, and irrigation activity."
  }
];

// Loop Tabs
const loopPanel = document.getElementById("loop-panel");
const loopTabs = document.querySelectorAll(".loop-tab");

function renderLoopStage(key) {
  const stage = LOOP_STAGES[key];
  loopPanel.innerHTML = `
    <div class="arch-top" style="margin-bottom: 0.6rem;">
      <h3>${stage.title}</h3>
      <span class="badge ${stage.badgeClass}">${stage.status}</span>
    </div>
    <p>${stage.body}</p>
  `;
}

loopTabs.forEach((tab) => {
  tab.addEventListener("click", () => {
    loopTabs.forEach((t) => {
      t.classList.remove("active");
      t.setAttribute("aria-selected", "false");
    });
    tab.classList.add("active");
    tab.setAttribute("aria-selected", "true");
    renderLoopStage(tab.dataset.stage);
  });
});

loopTabs.forEach((tab, index) => {
  tab.addEventListener("keydown", (event) => {
    if (!["ArrowLeft", "ArrowRight", "Home", "End"].includes(event.key)) return;
    event.preventDefault();
    const nextIndex = event.key === "Home" ? 0
      : event.key === "End" ? loopTabs.length - 1
      : (index + (event.key === "ArrowRight" ? 1 : -1) + loopTabs.length) % loopTabs.length;
    loopTabs[nextIndex].focus();
    loopTabs[nextIndex].click();
  });
});

renderLoopStage("sense");

// System Filter
const archGrid = document.getElementById("arch-grid");
const filterBtns = document.querySelectorAll(".filter-btn");

function renderSystem(filter) {
  const items = filter === "all" ? SYSTEM_ITEMS : SYSTEM_ITEMS.filter((i) => i.category === filter);
  archGrid.innerHTML = items
    .map(
      (item) => `
      <article class="arch-card">
        <div class="arch-top">
          <h3>${item.name}</h3>
          <span class="badge ${item.badgeClass}">${item.badge}</span>
        </div>
        <p>${item.note}</p>
      </article>
    `
    )
    .join("");
}

filterBtns.forEach((btn) => {
  btn.addEventListener("click", () => {
    filterBtns.forEach((b) => b.classList.remove("active"));
    btn.classList.add("active");
    filterBtns.forEach(item => item.setAttribute("aria-pressed", String(item === btn)));
    renderSystem(btn.dataset.filter);
  });
});

renderSystem("all");
filterBtns.forEach(item => item.setAttribute("aria-pressed", String(item.dataset.filter === "all")));

// Staggered tufts bend locally, then spring back as the pointer passes.
const meadow = document.querySelector(".plants-svg");
const grass = Array.from({ length: 60 }, (_, i) => {
  const tuft = document.createElementNS(meadow.namespaceURI, "path");
  const root = i * 24 + 12;
  const h = 27 + 13 * Math.sin(i * 2.4) + 18 * Math.cos(i * .32) ** 2;
  const blades = [-24, -11, 3, 18, 29].map((lean, j) => {
    const x = root + (j - 2) * 5;
    const tip = 320 - h * (1 - Math.abs(j - 2) * .17);
    return "M" + x + " 320 Q" + x + " 301 " + (x + lean) + " " + tip +
      " Q" + (x + 7) + " 303 " + (x + 6) + " 320Z";
  });
  tuft.setAttribute("d", blades.join(" "));
  tuft.setAttribute("fill", i % 2 ? "#059669" : "#34b978");
  tuft.setAttribute("opacity", ".48");
  tuft.classList.add("grass-clump");
  meadow.appendChild(tuft);
  return tuft;
});

// The garden and glass surfaces respond gently to a mouse or trackpad. This is
// deliberately disabled on touch-only devices and when less motion is requested.
const greenhouseFloor = document.querySelector(".greenhouse-floor");
const canUsePointerPlants = window.matchMedia("(hover: hover) and (pointer: fine)");
const reduceMotion = window.matchMedia("(prefers-reduced-motion: reduce)");
const pointerTargets = ".hero-card, .loop-panel, .obj-card, .tl-item, .arch-card, .check-item, .btn, .loop-tab, .filter-btn, .status-pill, .nav a";

if (canUsePointerPlants.matches && !reduceMotion.matches) {
  let plantFrame;
  let pointerX = 0;
  let pointerY = 0;
  let activeSurface;
  let previousX;
  let settle;
  function relax() {
    grass.forEach(tuft => tuft.style.removeProperty("--grass-wave"));
    previousX = undefined;
  }

  window.addEventListener("pointermove", (event) => {
    if (reduceMotion.matches || event.pointerType === "touch") return;
    pointerX = (event.clientX / window.innerWidth - 0.5) * 20;
    pointerY = (event.clientY / window.innerHeight - 0.5) * 12;

    if (plantFrame) return;
    plantFrame = window.requestAnimationFrame(() => {
      const x = pointerX / 20 + .5;
      const delta = x - (previousX ?? .5);
      previousX = x;
      if (delta) {
        const strength = Math.sign(delta) * Math.min(32, 12 + Math.abs(delta) * 550);
        const bounds = meadow.getBoundingClientRect();
        grass.forEach((tuft, i) => {
          const distance = Math.abs(bounds.left + (i + .5) / grass.length * bounds.width - x * innerWidth);
          if (distance < 180) tuft.style.setProperty("--grass-wave", strength * (1 - distance / 180) + "deg");
        });
        clearTimeout(settle);
        settle = setTimeout(relax, 155);
      }
      if (greenhouseFloor) {
        greenhouseFloor.style.setProperty("--plant-shift-x", `${pointerX.toFixed(1)}px`);
        greenhouseFloor.style.setProperty("--plant-shift-y", `${pointerY.toFixed(1)}px`);
      }
      document.body.style.setProperty("--cursor-x", `${event.clientX}px`);
      document.body.style.setProperty("--cursor-y", `${event.clientY}px`);
      plantFrame = undefined;
    });
  }, { passive: true });

  document.addEventListener("pointermove", (event) => {
    if (reduceMotion.matches || event.pointerType === "touch") return;
    const target = event.target.closest(pointerTargets);
    if (target !== activeSurface) {
      activeSurface?.classList.remove("pointer-reactive");
      activeSurface = target;
      activeSurface?.classList.add("pointer-reactive");
    }
    if (!activeSurface) return;
    const rect = activeSurface.getBoundingClientRect();
    const x = Math.min(100, Math.max(0, ((event.clientX - rect.left) / rect.width) * 100));
    const y = Math.min(100, Math.max(0, ((event.clientY - rect.top) / rect.height) * 100));
    activeSurface.style.setProperty("--panel-x", `${x}%`);
    activeSurface.style.setProperty("--panel-y", `${y}%`);
    activeSurface.style.setProperty("--tilt-x", `${((50 - y) / 50 * 2).toFixed(2)}deg`);
    activeSurface.style.setProperty("--tilt-y", `${((x - 50) / 50 * 2).toFixed(2)}deg`);
  }, { passive: true });

  document.documentElement.addEventListener("pointerleave", () => {
    cancelAnimationFrame(plantFrame);
    plantFrame = undefined;
    relax();
    greenhouseFloor?.style.setProperty("--plant-shift-x", "0px");
    greenhouseFloor?.style.setProperty("--plant-shift-y", "0px");
    activeSurface?.classList.remove("pointer-reactive");
    activeSurface = undefined;
  });
}

// Scroll-reveal animation as user slides down
const revealTargets = document.querySelectorAll(".section .container, .obj-card, .tl-item, .arch-card");
revealTargets.forEach((el) => el.classList.add("reveal"));

if ("IntersectionObserver" in window) {
  const observer = new IntersectionObserver(
    (entries) => {
      entries.forEach((entry) => {
        if (entry.isIntersecting) {
          entry.target.classList.add("visible");
          observer.unobserve(entry.target);
        }
      });
    },
    { threshold: 0.08, rootMargin: "0px 0px -30px 0px" }
  );
  revealTargets.forEach((el) => observer.observe(el));
} else {
  revealTargets.forEach((el) => el.classList.add("visible"));
}
