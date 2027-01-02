// Route Pi exclusively through the magpie gateway and discover every model
// magpie exposes via GET /v1/models so /model shows all gateway models and
// never falls back to direct provider credentials.

import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import {
	anthropicMessagesApi,
	type Model,
	type Provider,
	type RefreshModelsContext,
	type ThinkingLevelMap,
} from "@earendil-works/pi-ai/compat";
import { builtinProviders } from "@earendil-works/pi-ai/providers/all";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

const DEFAULT_BASE_URL = "http://thinklab.tailc2d9.ts.net:3425";
const DEFAULT_API_KEY = "!~/dotfiles/magpie/gateway-key";
const CONTEXT_WINDOW_CAP = 256_000;
const MAX_OUTPUT_CAP = 128_000;
const STARTUP_FETCH_TIMEOUT_MS = 2_500;
const REFRESH_FETCH_TIMEOUT_MS = 8_000;

interface MagpieConfig {
	baseUrl: string;
	apiKey: string;
}

interface MagpieModelEntry {
	id?: unknown;
	name?: unknown;
	display_name?: unknown;
	context_window?: unknown;
	context_length?: unknown;
	max_output_tokens?: unknown;
	reasoning?: unknown;
	reasoning_levels?: unknown;
	supported_reasoning_levels?: unknown;
	modalities?: {
		input?: unknown;
		output?: unknown;
	};
	pricing?: {
		prompt?: unknown;
		completion?: unknown;
		input_cache_read?: unknown;
		input_cache_write?: unknown;
	};
}

function isRecord(value: unknown): value is Record<string, unknown> {
	return typeof value === "object" && value !== null && !Array.isArray(value);
}

function getAgentDir(): string {
	return process.env.PI_CODING_AGENT_DIR?.trim() || join(homedir(), ".pi", "agent");
}

function readMagpieConfig(): MagpieConfig {
	let baseUrl = DEFAULT_BASE_URL;
	let apiKey = DEFAULT_API_KEY;
	try {
		const raw = readFileSync(join(getAgentDir(), "models.json"), "utf8");
		const parsed: unknown = JSON.parse(raw);
		if (isRecord(parsed) && isRecord(parsed.providers) && isRecord(parsed.providers.magpie)) {
			const magpie = parsed.providers.magpie;
			if (typeof magpie.baseUrl === "string" && magpie.baseUrl.trim()) {
				baseUrl = magpie.baseUrl.trim();
			}
			if (typeof magpie.apiKey === "string" && magpie.apiKey.trim()) {
				apiKey = magpie.apiKey.trim();
			}
		}
	} catch {
		// Fall back to defaults when models.json is missing or unreadable.
	}
	return { baseUrl: baseUrl.replace(/\/+$/u, ""), apiKey };
}

function resolveApiKeyValue(raw: string): string | undefined {
	if (raw.startsWith("!")) {
		const command = raw.slice(1).trim();
		if (!command) return undefined;
		try {
			const out = execFileSync("sh", ["-c", command], {
				encoding: "utf8",
				timeout: 5_000,
				stdio: ["ignore", "pipe", "ignore"],
			}).trim();
			return out || undefined;
		} catch {
			return undefined;
		}
	}
	if (raw.startsWith("$")) {
		const name = raw.startsWith("${") && raw.endsWith("}") ? raw.slice(2, -1) : raw.slice(1);
		const value = process.env[name]?.trim();
		return value || undefined;
	}
	return raw.trim() || undefined;
}

function perMillion(value: unknown): number {
	const num = Number(value);
	if (!Number.isFinite(num) || num < 0) return 0;
	return Math.round(num * 1e9) / 1e3;
}

function extractReasoningLevels(entry: MagpieModelEntry): string[] {
	if (Array.isArray(entry.reasoning_levels)) {
		return entry.reasoning_levels.filter((level): level is string => typeof level === "string" && level.trim() !== "");
	}
	if (Array.isArray(entry.supported_reasoning_levels)) {
		return entry.supported_reasoning_levels
			.map((item) => (isRecord(item) && typeof item.effort === "string" ? item.effort : undefined))
			.filter((level): level is string => typeof level === "string" && level.trim() !== "");
	}
	return [];
}

function buildThinkingLevelMap(levels: string[]): ThinkingLevelMap | undefined {
	if (levels.length === 0) return undefined;
	const supported = new Set(levels.map((level) => level.toLowerCase()));
	const canTurnOff = supported.has("none") || supported.has("off");
	return {
		...(canTurnOff ? {} : { off: null }),
		minimal: supported.has("minimal") ? "minimal" : null,
		low: supported.has("low") ? "low" : null,
		medium: supported.has("medium") ? "medium" : null,
		high: supported.has("high") ? "high" : null,
		...(supported.has("xhigh") ? { xhigh: "xhigh" } : {}),
		...(supported.has("max") ? { max: "max" } : {}),
	};
}

function mapMagpieModel(entry: MagpieModelEntry, baseUrl: string): Model<"anthropic-messages"> | undefined {
	const id = typeof entry.id === "string" ? entry.id.trim() : "";
	if (!id) return undefined;

	const outputModalities = Array.isArray(entry.modalities?.output)
		? entry.modalities.output.filter((m): m is string => typeof m === "string")
		: [];
	if (outputModalities.length > 0 && !outputModalities.includes("text")) {
		return undefined;
	}

	const inputModalities = Array.isArray(entry.modalities?.input)
		? entry.modalities.input.filter((m): m is string => typeof m === "string")
		: [];
	const input: ("text" | "image")[] = inputModalities.includes("image") ? ["text", "image"] : ["text"];

	const rawContext = Number(entry.context_window ?? entry.context_length);
	const contextWindow = Math.min(
		Number.isFinite(rawContext) && rawContext > 0 ? rawContext : CONTEXT_WINDOW_CAP,
		CONTEXT_WINDOW_CAP,
	);
	const rawMaxOut = Number(entry.max_output_tokens);
	const maxTokens = Math.min(
		Number.isFinite(rawMaxOut) && rawMaxOut > 0 ? rawMaxOut : MAX_OUTPUT_CAP,
		MAX_OUTPUT_CAP,
	);

	const levels = extractReasoningLevels(entry);
	const reasoning = Boolean(entry.reasoning) || levels.length > 0;
	const thinkingLevelMap = reasoning ? buildThinkingLevelMap(levels) : undefined;
	const isClaude = id.toLowerCase().includes("claude");
	const isAlias = id.startsWith("auto/") || id.startsWith("group/");
	const name =
		(typeof entry.display_name === "string" && entry.display_name.trim()) ||
		(typeof entry.name === "string" && entry.name.trim()) ||
		id;

	return {
		id,
		name,
		api: "anthropic-messages",
		provider: "magpie",
		baseUrl,
		reasoning,
		...(thinkingLevelMap ? { thinkingLevelMap } : {}),
		input,
		cost: {
			input: perMillion(entry.pricing?.prompt),
			output: perMillion(entry.pricing?.completion),
			cacheRead: perMillion(entry.pricing?.input_cache_read),
			cacheWrite: perMillion(entry.pricing?.input_cache_write),
		},
		contextWindow,
		maxTokens,
		...(isAlias ? { rank: 1 } : {}),
		...(reasoning
			? {
					compat: {
						forceAdaptiveThinking: true,
						...(!isClaude ? { allowEmptySignature: true } : {}),
					},
				}
			: {}),
	};
}

async function fetchMagpieModels(
	baseUrl: string,
	apiKey: string,
	signal: AbortSignal | undefined,
	timeoutMs: number,
): Promise<Model<"anthropic-messages">[]> {
	const timeoutSignal = AbortSignal.timeout(timeoutMs);
	const effectiveSignal = signal ? AbortSignal.any([signal, timeoutSignal]) : timeoutSignal;
	const normalizedBase = baseUrl.replace(/\/+$/u, "");
	const response = await fetch(`${normalizedBase}/v1/models`, {
		headers: {
			accept: "application/json",
			"x-api-key": apiKey,
		},
		signal: effectiveSignal,
	});
	if (!response.ok) {
		throw new Error(`magpie /v1/models returned HTTP ${response.status}`);
	}
	const payload: unknown = await response.json();
	const entries = isRecord(payload) && Array.isArray(payload.data) ? payload.data : [];
	const models: Model<"anthropic-messages">[] = [];
	for (const entry of entries) {
		if (!isRecord(entry)) continue;
		const mapped = mapMagpieModel(entry as MagpieModelEntry, normalizedBase);
		if (mapped) models.push(mapped);
	}
	models.sort((a, b) => (a.rank ?? 0) - (b.rank ?? 0) || a.id.localeCompare(b.id));
	return models;
}

function createDisabledProvider(id: string, name: string): Provider {
	const fail = (): never => {
		throw new Error(`Provider "${id}" is disabled; Pi is configured to route only via magpie.`);
	};
	return {
		id,
		name,
		auth: {
			apiKey: {
				name: "Disabled (routed via magpie)",
				check: async () => undefined,
				resolve: async () => undefined,
				login: async () => fail(),
			},
		},
		getModels: () => [],
		getAllModels: () => [],
		stream: () => fail(),
		streamSimple: () => fail(),
	};
}

export default async function (pi: ExtensionAPI) {
	// Hide every built-in provider so /model and model resolution only ever use magpie.
	const disabledIds = new Map<string, string>();
	for (const provider of builtinProviders()) {
		if (provider.id !== "magpie") {
			disabledIds.set(provider.id, provider.name);
		}
	}
	disabledIds.set("google-ai-ultra", "Google AI Ultra");
	for (const [id, name] of disabledIds) {
		pi.registerProvider(createDisabledProvider(id, name));
	}

	const config = readMagpieConfig();
	let cachedApiKey: string | undefined;
	const getApiKey = (): string | undefined => {
		if (cachedApiKey !== undefined) return cachedApiKey;
		cachedApiKey = resolveApiKeyValue(config.apiKey);
		return cachedApiKey;
	};

	let liveModels: readonly Model<"anthropic-messages">[] = [];
	let fetchedAtStartup = false;

	if (process.env.PI_OFFLINE === undefined) {
		const key = getApiKey();
		if (key) {
			try {
				const initial = await fetchMagpieModels(config.baseUrl, key, undefined, STARTUP_FETCH_TIMEOUT_MS);
				if (initial.length > 0) {
					liveModels = initial;
					fetchedAtStartup = true;
				}
			} catch {
				// Offline or gateway unreachable: refreshModels restores the cached snapshot from models-store.json.
			}
		}
	}

	const magpieProvider: Provider<"anthropic-messages"> = {
		id: "magpie",
		name: "Magpie",
		baseUrl: config.baseUrl,
		chatApis: ["anthropic-messages"],
		auth: {
			apiKey: {
				name: "Magpie gateway key",
				check: async () => (getApiKey() ? { type: "api_key", source: "magpie gateway key" } : undefined),
				resolve: async () => {
					const key = getApiKey();
					return key ? { auth: { apiKey: key }, source: "magpie gateway key" } : undefined;
				},
				login: async () => {
					throw new Error("Configure the Magpie gateway key via ~/dotfiles/setup-magpie.sh.");
				},
			},
		},
		getModels: () => liveModels,
		getAllModels: () => liveModels,
		refreshModels: async (context: RefreshModelsContext) => {
			if (liveModels.length === 0) {
				const stored = (context.stored?.models ?? []).filter(
					(model): model is Model<"anthropic-messages"> =>
						model.provider === "magpie" && (model.type === undefined || model.type === "chat"),
				);
				if (stored.length > 0) {
					await context.publish({
						update: () => {
							liveModels = stored;
						},
					});
				}
			} else if (fetchedAtStartup) {
				fetchedAtStartup = false;
				await context.publish({
					persist: { models: liveModels, checkedAt: Date.now() },
				});
			}

			if (!context.allowNetwork || context.signal.aborted) return;

			const key =
				(context.credential?.type === "api_key" && context.credential.key?.trim()) || getApiKey();
			if (!key) return;

			const effectiveBaseUrl = (context.baseUrl ?? config.baseUrl).replace(/\/+$/u, "");
			const refreshed = await fetchMagpieModels(
				effectiveBaseUrl,
				key,
				context.signal,
				REFRESH_FETCH_TIMEOUT_MS,
			);
			if (context.signal.aborted || refreshed.length === 0) return;

			await context.publish({
				persist: { models: refreshed, checkedAt: Date.now() },
				update: () => {
					liveModels = refreshed;
				},
			});
		},
		stream: (model, context, options) => anthropicMessagesApi().stream(model, context, options),
		streamSimple: (model, context, options) => anthropicMessagesApi().streamSimple(model, context, options),
	};

	pi.registerProvider(magpieProvider);
}
