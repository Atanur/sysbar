// Types for Sysbar extensions, API version 1. Put this file beside your main.js and add
// `/// <reference path="./sysbar.d.ts" />` at the top of it for completion in your editor.

declare namespace sysbar {
  /** The API this Sysbar runs. */
  const apiVersion: 1;

  /** A row shown in the Command Bar after a command runs. Return does the first of open, copy and run it has. */
  interface Row {
    title: string;
    subtitle?: string;
    /** An SF Symbol name, such as "star" or "link". */
    symbol?: string;
    /** An http, https or mailto address to open. */
    open?: string;
    /** Text to put on the clipboard. */
    copy?: string;
    /** Runs when the row is chosen; may return more rows. */
    run?: () => Result | Promise<Result>;
    /** On the Extensions tab: shown at the row's end, such as a number or a state. */
    value?: string | number;
    /** On the Extensions tab: 0 to 1, drawn as a bar under the row. */
    progress?: number;
  }

  /** A titled group of rows on the extension's card in the island's Extensions tab. */
  interface Section {
    title?: string;
    rows: Row[];
  }

  /** What a command or a row's run may return: rows to show, an address to open, text to copy, or nothing. */
  type Result = void | undefined | { rows: Row[] } | { open: string } | { copy: string };

  interface Command {
    /** Stays the same between versions, so the Command Bar remembers how often it is used. */
    id?: string;
    title: string;
    subtitle?: string;
    symbol?: string;
    /** Other words that find it. */
    keywords?: string[];
    run: () => Result | Promise<Result>;
  }

  /**
   * Adds the extension's commands to the Command Bar, and its card to the island's Extensions tab.
   * `panel` is asked for the card each time the tab opens, and every 30 seconds while it stays open.
   * Calling register again replaces both.
   */
  function register(definition: {
    commands?: Command[];
    panel?: () => { sections: Section[] } | { rows: Row[] } | Promise<{ sections: Section[] } | { rows: Row[] }>;
  }): void;

  /** What the extension shows beside the notch, in the island's Extensions item. */
  namespace island {
    /** An SF Symbol and up to 16 characters. Updates faster than once a second are merged. */
    function set(value: { symbol?: string; text?: string } | null): void;
    function clear(): void;
  }

  interface Response {
    status: number;
    ok: boolean;
    /** Header names are lowercase. */
    headers: Record<string, string>;
    text(): Promise<string>;
    json(): Promise<any>;
  }

  /** Needs the "network" permission; the host must be in the manifest's "network" list. */
  function fetch(
    url: string,
    options?: { method?: "GET" | "POST" | "PUT" | "PATCH" | "DELETE" | "HEAD"; headers?: Record<string, string>; body?: string },
  ): Promise<Response>;

  /** The extension's own values, kept as JSON on this Mac, up to 1 MB. */
  namespace storage {
    function get<T = any>(key: string): T | undefined;
    function set(key: string, value: any): void;
    function remove(key: string): void;
  }

  /** Needs the "notifications" permission. */
  function notify(title: string, body?: string): void;

  /** Opens an http, https or mailto address. */
  function open(url: string): void;

  namespace clipboard {
    /** Needs the "clipboardWrite" permission. */
    function writeText(text: string): void;
    /** Needs the "clipboardRead" permission. */
    function readText(): string | null;
  }
}

declare const console: {
  log(...values: any[]): void;
  info(...values: any[]): void;
  warn(...values: any[]): void;
  error(...values: any[]): void;
};

declare function setTimeout(callback: (...args: any[]) => void, milliseconds?: number, ...args: any[]): number;
declare function clearTimeout(id: number): void;
/** At most once a second. */
declare function setInterval(callback: () => void, milliseconds: number): number;
declare function clearInterval(id: number): void;
