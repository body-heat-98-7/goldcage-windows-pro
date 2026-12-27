// Clash Verge Rev — Global Extend Script (全局扩展脚本)
// Part of GoldCage Windows Pro Pack (upstream: https://github.com/jidouqie/goldcage)
//
// What this script does WITHOUT touching your base subscription file:
// 1. Strips legacy Shadowsocks (*-SS) nodes from active runtime to reduce GFW/probe exposure.
// 2. Builds 4 chained relays using your Asian relay nodes (Taiwan / Tokyo, both Hy2 UDP & VLESS TCP)
//    via `dialer-proxy` -> US VLESS exit node, so ALL 6 paths share the EXACT SAME US exit IP
//    (<YOUR_US_VPS_IP>) over cloud private backbone!
//    Key engineering insight: Hy2 (UDP/QUIC) -> VLESS (TCP) avoids classic TCP-over-TCP meltdown
//    during evening peak hours when VLESS -> VLESS stalls.
// 3. Configures `GoldCage-LA` as a 20s-interval auto-fallback group with ZERO non-US fallback.

const CONFIG = {
  // Rename these to match the exact node names in your own Clash subscription
  usVless: "洛杉矶-VLESS",
  usHy2: "洛杉矶-Hy2",
  twVless: "台湾-VLESS",
  jpVless: "东京-VLESS",
  twHy2: "台湾-Hy2",
  jpHy2: "东京-Hy2",

  // Optional: also append chained US relays into your daily manual selector group
  dailyGroupName: "Premium",

  // Dedicated GoldCage fallback group (must match `proxy:` in merge-listener.yaml)
  goldCageGroupName: "GoldCage-LA",
  healthCheckUrl: "https://www.gstatic.com/generate_204",
  checkIntervalSec: 20,
  checkTimeoutMs: 2500,
};

function main(config, profileName) {
  if (!config || !Array.isArray(config.proxies)) {
    return config;
  }

  // 1. Remove legacy Shadowsocks nodes (*-SS) from active runtime
  const removedNames = new Set(
    config.proxies
      .filter((p) => p && (p.type === "ss" || (typeof p.name === "string" && p.name.endsWith("-SS"))))
      .map((p) => p.name)
  );
  config.proxies = config.proxies.filter((p) => p && !removedNames.has(p.name));

  if (Array.isArray(config["proxy-groups"])) {
    for (const g of config["proxy-groups"]) {
      if (g && Array.isArray(g.proxies)) {
        g.proxies = g.proxies.filter((n) => !removedNames.has(n));
      }
    }
  }

  // 2. Clone US VLESS with Hy2 (UDP/QUIC) & VLESS (TCP) dialer-proxy relays
  //    All generated relays terminate on the exact same US exit IP.
  const usVlessNode = config.proxies.find((p) => p && p.name === CONFIG.usVless);
  const relaySpecs = [
    { name: "台湾Hy2→洛杉矶-VLESS", via: CONFIG.twHy2 },
    { name: "东京Hy2→洛杉矶-VLESS", via: CONFIG.jpHy2 },
    { name: "台湾→洛杉矶-VLESS", via: CONFIG.twVless },
    { name: "东京→洛杉矶-VLESS", via: CONFIG.jpVless },
  ];

  const relayNames = [];
  if (usVlessNode) {
    for (const spec of relaySpecs) {
      const hasVia = config.proxies.some((p) => p && p.name === spec.via);
      if (hasVia && !config.proxies.some((p) => p && p.name === spec.name)) {
        config.proxies.push({
          ...usVlessNode,
          name: spec.name,
          "dialer-proxy": spec.via,
        });
        relayNames.push(spec.name);
      }
    }
  }

  if (!Array.isArray(config["proxy-groups"])) {
    config["proxy-groups"] = [];
  }

  // 3. Expose chained relays in your daily manual selector group (optional)
  const dailyGroup = config["proxy-groups"].find((g) => g && g.name === CONFIG.dailyGroupName);
  if (dailyGroup && Array.isArray(dailyGroup.proxies)) {
    for (const r of relayNames) {
      if (!dailyGroup.proxies.includes(r)) {
        dailyGroup.proxies.push(r);
      }
    }
  }

  // 4. Build strict US-only auto-fallback group (NEVER falls back to TW/JP/DIRECT!)
  //    Priority: QUIC-outer relays (no TCP-over-TCP) -> TCP relays -> Direct US TCP -> Direct US UDP
  const desired = [...relayNames];
  if (usVlessNode) desired.push(CONFIG.usVless);
  if (config.proxies.some((p) => p && p.name === CONFIG.usHy2)) {
    desired.push(CONFIG.usHy2);
  }

  let gcGroup = config["proxy-groups"].find((g) => g && g.name === CONFIG.goldCageGroupName);
  if (gcGroup) {
    gcGroup.type = "fallback";
    gcGroup.url = CONFIG.healthCheckUrl;
    gcGroup.interval = CONFIG.checkIntervalSec;
    gcGroup.timeout = CONFIG.checkTimeoutMs;
    gcGroup.lazy = true;
    gcGroup.proxies = desired;
  } else if (desired.length > 0) {
    config["proxy-groups"].push({
      name: CONFIG.goldCageGroupName,
      type: "fallback",
      url: CONFIG.healthCheckUrl,
      interval: CONFIG.checkIntervalSec,
      timeout: CONFIG.checkTimeoutMs,
      lazy: true,
      proxies: desired,
    });
  }

  return config;
}
