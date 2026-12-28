// Dashboard strategy that builds the cleaning dashboard from all automations
// created from the "Ask to clean" blueprint. New automations show up by
// themselves, there is no second copy of the cleaning plan.
//
// Options:
//   style: default | mushroom
//   quick_clean: { name, script }

const BLUEPRINT = "ask_to_clean.yaml";
const WEEKDAYS = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"];
const MODES = {
  sweeping: "Nur saugen",
  mopping: "Nur wischen",
  sweeping_and_mopping: "Saugen + wischen",
  mopping_after_sweeping: "Saugen, dann wischen",
};
const ICONS = {
  sweeping: "mdi:broom",
  mopping: "mdi:pail",
  sweeping_and_mopping: "mdi:robot-vacuum",
  mopping_after_sweeping: "mdi:robot-vacuum",
};

const asList = (value) => (value == null ? [] : [].concat(value));

async function loadPlans(hass) {
  const ids = Object.keys(hass.states).filter((id) => id.startsWith("automation."));
  const plans = await Promise.all(
    ids.map(async (entity) => {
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
      const blueprint = config?.use_blueprint;
      if (!blueprint?.path?.endsWith(BLUEPRINT)) return null;

      const input = blueprint.input ?? {};
      const exceptions = ["rooms_sweeping", "rooms_mopping", "rooms_sweeping_and_mopping"].some(
        (key) => asList(input[key]).length > 0,
      );
      const mode = MODES[input.cleaning_mode] ?? "Aktueller Modus";
      return {
        entity,
        rooms: asList(input.rooms).map((id) => hass.areas[id]?.name ?? id).join(", "),
        time: String(input.start_time ?? "10:00:00"),
        days: asList(input.weekdays ?? WEEKDAYS).map((day) => WEEKDAYS.indexOf(day)),
        mode: exceptions ? `${mode} (mit Ausnahmen)` : mode,
        icon: ICONS[input.cleaning_mode] ?? "mdi:robot-vacuum",
      };
    }),
  );
  return plans.filter(Boolean);
}

// Jinja template that sorts the plans by their next run. It is evaluated by
// Home Assistant, so the dashboard stays correct while it is open.
const upcoming = (plans) => `
{%- set names = ['Mo','Di','Mi','Do','Fr','Sa','So'] -%}
{%- set ns = namespace(runs=[]) -%}
{%- for p in ${JSON.stringify(plans)} if is_state(p.entity, 'on') -%}
  {%- set next = namespace(at=none) -%}
  {%- for d in range(8) if next.at is none -%}
    {%- set at = today_at(p.time) + timedelta(days=d) -%}
    {%- if at > now() and at.weekday() in p.days -%}{%- set next.at = at -%}{%- endif -%}
  {%- endfor -%}
  {%- if next.at is not none -%}
    {%- set days = (next.at.date() - now().date()).days -%}
    {%- set day = 'Heute' if days == 0 else 'Morgen' if days == 1
                  else names[next.at.weekday()] ~ ', ' ~ next.at.strftime('%d.%m.') -%}
    {%- set ns.runs = ns.runs + [dict(p, ts=as_timestamp(next.at),
                                      when=day ~ ', ' ~ next.at.strftime('%H:%M') ~ ' Uhr')] -%}
  {%- endif -%}
{%- endfor -%}
{%- set runs = ns.runs | sort(attribute='ts') -%}`;

const heading = (title, icon) => ({ type: "heading", heading: title, icon });
const full = { grid_options: { columns: "full" } };
const perform = (action, target, data) => ({
  action: "perform-action",
  perform_action: action,
  ...(target && { target }),
  ...(data && { data }),
});
const trigger = (plan) => perform("automation.trigger", { entity_id: plan.entity });

const STYLES = {
  default: {
    vacuum: (entity) => ({
      type: "tile",
      entity,
      features: [{ type: "vacuum-commands", commands: ["start_pause", "stop", "return_home"] }],
      ...full,
    }),
    upcoming: (plans) => [
      {
        type: "markdown",
        content: `${upcoming(plans)}
{% for r in runs %}
**{{ r.rooms }}**
{{ r.when }} · {{ r.mode }}
{% else %}
Keine Reinigung geplant.
{% endfor %}`,
        ...full,
      },
    ],
    start: (plan) => ({
      type: "button",
      name: `${plan.rooms} (${plan.mode})`,
      icon: plan.icon,
      icon_height: "32px",
      tap_action: trigger(plan),
      grid_options: { columns: 6, rows: 2 },
    }),
    quick: (quick) => ({
      type: "button",
      name: quick.name,
      icon: "mdi:broom",
      icon_height: "32px",
      tap_action: perform(quick.script),
      grid_options: { columns: 12, rows: 2 },
    }),
  },

  mushroom: {
    vacuum: (entity) => ({
      type: "custom:mushroom-vacuum-card",
      entity,
      icon_animation: true,
      commands: ["start_pause", "stop", "return_home"],
      ...full,
    }),
    upcoming: (plans) =>
      plans.map((_, i) => {
        const run = (value) => `${upcoming(plans)}{{ runs[${i}].${value} if runs | count > ${i} else '' }}`;
        return {
          type: "custom:mushroom-template-card",
          primary: `${upcoming(plans)}{{ runs[${i}].rooms if runs | count > ${i} else 'Ausgeschaltet' }}`,
          secondary: `${upcoming(plans)}{{ runs[${i}].when ~ ' · ' ~ runs[${i}].mode if runs | count > ${i} else '' }}`,
          icon: run("icon"),
          color: i === 0 ? "green" : "blue",
          tap_action: { action: "none" },
          ...full,
        };
      }),
    start: (plan) => ({
      type: "custom:mushroom-template-card",
      primary: plan.rooms,
      secondary: plan.mode,
      icon: "mdi:play",
      color: "teal",
      tap_action: trigger(plan),
      ...full,
    }),
    quick: (quick) => ({
      type: "custom:mushroom-template-card",
      primary: quick.name,
      secondary: "Startet sofort, ohne Nachfrage",
      icon: "mdi:broom",
      color: "orange",
      tap_action: perform(quick.script),
      ...full,
    }),
  },
};

class CleaningDashboardStrategy extends HTMLElement {
  static async generate(config, hass) {
    const style = STYLES[config.style ?? "default"];
    const vacuum = Object.values(hass.entities).find(
      (e) => e.platform === "dreame_vacuum" && e.entity_id.startsWith("vacuum."),
    );

    let plans = [];
    let note;
    try {
      plans = await loadPlans(hass);
      if (!plans.length) note = "Noch keine Automation aus dem Blueprint „Ask to clean“ vorhanden.";
    } catch {
      note = hass.user?.is_admin
        ? "Der Putzplan konnte nicht geladen werden."
        : "Den Putzplan können nur Administratoren sehen.";
    }

    const status = [heading("Saugroboter", "mdi:robot-vacuum")];
    if (vacuum) status.push(style.vacuum(vacuum.entity_id));
    status.push(heading("Nächste Reinigungen", "mdi:calendar-clock"));
    status.push(...(note ? [{ type: "markdown", content: note, ...full }] : style.upcoming(plans)));

    const start = [];
    if (plans.length) start.push(heading("Jetzt starten", "mdi:play-circle-outline"), ...plans.map(style.start));
    if (config.quick_clean) start.push(heading("Schnellreinigung", "mdi:lightning-bolt"), style.quick(config.quick_clean));

    return {
      views: [
        {
          title: "Putzplan",
          type: "sections",
          max_columns: 2,
          sections: [status, start].filter((c) => c.length).map((cards) => ({ type: "grid", cards })),
        },
      ],
    };
  }
}

customElements.define("ll-strategy-dashboard-cleaning", CleaningDashboardStrategy);
