const env = import.meta.env ?? {};

export const backendUrl = env.VITE_BACKEND_URL ?? "https://api.feedhanjum.link";
export const frontendUrl = env.VITE_FRONTEND_URL === ""
  ? globalThis.location.origin
  : env.VITE_FRONTEND_URL ?? "https://feedhanjum.link";
