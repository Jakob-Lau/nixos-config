// Dashboard sections that are built from all automations created from the
// "Ask to clean" blueprint. New automations show up after reloading the page.
//
// Use it as a section of a normal dashboard:
//   strategy:
//     type: custom:cleaning-plan
//     show: upcoming | start

const BLUEPRINT = "ask_to_clean.yaml";
const WEEKDAYS = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"];
const MODES = {
  sweeping: { name: "Nur saugen", icon: "mdi:broom" },
  mopping: { name: "Nur wischen", icon: "mdi:pail" },
  sweeping_and_mopping: { name: "Saugen + wischen", icon: "mdi:robot-vacuum" },
  mopping_after_sweeping: { name: "Saugen, dann wischen", icon: "mdi:robot-vacuum" },
};
const CURRENT_MODE = { name: "Aktueller Modus", icon: "mdi:robot-vacuum" };
const EXCEPTIONS = ["rooms_sweeping", "rooms_mopping", "rooms_sweeping_and_mopping"];

const asList = (value) => (value == null ? [] : [].concat(value));

async function loadPlan(hass, entity) {
  // Only automations created in the web UI have an ID and can be read
  const id = hass.states[entity].attributes.id;
  if (!id) return null;

  let config;
  try {
    config = await hass.callApi("GET", `config/automation/config/${id}`);
  } catch (err) {
    if (err.status_code === 404) return null;
    throw err;
  }
  const blueprint = config.use_blueprint;
  if (!blueprint?.path?.endsWith(BLUEPRINT)) return null;

  const input = blueprint.input ?? {};
  const mode = MODES[input.cleaning_mode] ?? CURRENT_MODE;
  const hasExceptions = EXCEPTIONS.some((key) => asList(input[key]).length > 0);
  return {
    entity,
    rooms: asList(input.rooms).map((area) => hass.areas[area]?.name ?? area).join(", "),
    time: String(input.start_time ?? "10:00:00"),
    days: asList(input.weekdays ?? WEEKDAYS).map((day) => WEEKDAYS.indexOf(day)),
    mode: hasExceptions ? `${mode.name} (mit Ausnahmen)` : mode.name,
    icon: mode.icon,
  };
}

async function loadPlans(hass) {
  const entities = Object.keys(hass.states).filter((id) => id.startsWith("automation."));
  return (await Promise.all(entities.map((entity) => loadPlan(hass, entity)))).filter(Boolean);
}

// Jinja template that sorts the plans by their next run. It is evaluated by
// Home Assistant, so the dates stay correct while the dashboard is open.
const upcoming = (plans, index, value) => `
{%- set names = ['Mo','Di','Mi','Do','Fr','Sa','So'] -%}
{%- set ns = namespace(runs=[]) -%}
{%- for p in ${JSON.stringify(plans)} -%}
  {%- set next = namespace(at=none) -%}
  {%- for d in range(8) if next.at is none and is_state(p.entity, 'on') -%}
    {%- set at = today_at(p.time) + timedelta(days=d) -%}
    {%- if at > now() and at.weekday() in p.days -%}{%- set next.at = at -%}{%- endif -%}
  {%- endfor -%}
  {%- if next.at is none -%}
    {%- set ns.runs = ns.runs + [dict(p, ts=9999999999, when='Ausgeschaltet')] -%}
  {%- else -%}
    {%- set days = (next.at.date() - now().date()).days -%}
    {%- set day = 'Heute' if days == 0 else 'Morgen' if days == 1
                  else names[next.at.weekday()] ~ ', ' ~ next.at.strftime('%d.%m.') -%}
    {%- set ns.runs = ns.runs + [dict(p, ts=as_timestamp(next.at),
                                      when=day ~ ', ' ~ next.at.strftime('%H:%M') ~ ' Uhr')] -%}
  {%- endif -%}
{%- endfor -%}
{%- set run = (ns.runs | sort(attribute='ts'))[${index}] -%}
{{ ${value} }}`;

const card = (options) => ({
  type: "custom:mushroom-template-card",
  color: "blue",
  tap_action: { action: "none" },
  grid_options: { columns: "full" },
  ...options,
});

const SECTIONS = {
  upcoming: {
    heading: { heading: "Nächste Reinigungen", icon: "mdi:calendar-clock" },
    cards: (plans) =>
      plans.map((_, index) =>
        card({
          primary: upcoming(plans, index, "run.rooms"),
          secondary: upcoming(plans, index, "run.when ~ ' · ' ~ run.mode"),
          icon: upcoming(plans, index, "run.icon"),
        }),
      ),
  },
  start: {
    heading: { heading: "Putzplan jetzt starten", icon: "mdi:play-circle-outline" },
    cards: (plans) =>
      plans.map((plan) =>
        card({
          primary: plan.rooms,
          secondary: plan.mode,
          icon: "mdi:play",
          tap_action: {
            action: "perform-action",
            perform_action: "automation.trigger",
            target: { entity_id: plan.entity },
          },
        }),
      ),
  },
};

class CleaningPlanStrategy extends HTMLElement {
  static async generate(config, hass) {
    const section = SECTIONS[config.show ?? "upcoming"];
    let cards;
    try {
      cards = section.cards(await loadPlans(hass));
      if (!cards.length) {
        cards = [{ type: "markdown", content: "Noch keine Automation aus „Ask to clean“ vorhanden." }];
      }
    } catch {
      // Home Assistant only lets administrators read automations
      const content = hass.user?.is_admin
        ? "Der Putzplan konnte nicht geladen werden."
        : "Den Putzplan können nur Administratoren sehen.";
      cards = [{ type: "markdown", content }];
    }
    return { type: "grid", cards: [{ type: "heading", ...section.heading }, ...cards] };
  }
}

customElements.define("ll-strategy-section-cleaning-plan", CleaningPlanStrategy);
