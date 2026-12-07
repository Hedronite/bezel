#!/usr/bin/env node
/**
 * Independent TypeScript caller/reference oracle for Stage A cross-audit.
 *
 * Uses the target repo's own `node_modules/typescript` compiler API directly
 * (zero Sirius or Phantom code) to compute unique `(workspace_rel_file, line)`
 * reference sites for a target symbol at `(file, line, symbol)`.
 */

import fs from "node:fs";
import path from "node:path";
import { createRequire } from "node:module";

function parseArgs(argv) {
  const out = { tsconfigs: [] };
  for (let i = 2; i < argv.length; i++) {
    const k = argv[i];
    if (k === "--repo") out.repo = argv[++i];
    else if (k === "--file") out.file = argv[++i];
    else if (k === "--line") out.line = Number(argv[++i]);
    else if (k === "--symbol") out.symbol = argv[++i];
    else if (k === "--tsconfig") out.tsconfigs.push(argv[++i]);
    else if (k === "--include-imports") out.includeImports = true;
    else if (k === "--calls-only") out.callsOnly = true;
    else throw new Error(`Unknown flag: ${k}`);
  }
  if (!out.repo || !out.file || !out.line || !out.symbol) {
    throw new Error(
      "Usage: node ts_oracle.mjs --repo <DIR> --file <REL_FILE> --line <1-BASED> --symbol <NAME> [--tsconfig <REL>] [--calls-only]"
    );
  }
  return out;
}

function loadTypeScript(repoAbs) {
  const req = createRequire(path.join(repoAbs, "package.json"));
  try {
    return req("typescript");
  } catch {
    const fallbackReq = createRequire(import.meta.url);
    return fallbackReq("typescript");
  }
}

function discoverTsconfigs(repoAbs) {
  const found = [];
  const skip = new Set(["node_modules", ".git", "dist", "build", ".next", ".turbo", "coverage"]);
  function walk(dir, depth) {
    if (depth > 4) return;
    let entries;
    try {
      entries = fs.readdirSync(dir, { withFileTypes: true });
    } catch {
      return;
    }
    for (const ent of entries) {
      if (ent.isSymbolicLink()) continue;
      const full = path.join(dir, ent.name);
      if (ent.isDirectory()) {
        if (!skip.has(ent.name)) walk(full, depth + 1);
      } else if (ent.isFile() && /^tsconfig(\..+)?\.json$/.test(ent.name)) {
        found.push(full);
      }
    }
  }
  walk(repoAbs, 0);
  return found.sort();
}

function expandConfigList(ts, configPaths) {
  const seen = new Set();
  const queue = [...configPaths.map((p) => path.resolve(p))];
  const concrete = [];
  while (queue.length > 0) {
    const cfgPath = queue.shift();
    if (seen.has(cfgPath) || !fs.existsSync(cfgPath)) continue;
    seen.add(cfgPath);
    const read = ts.readConfigFile(cfgPath, ts.sys.readFile);
    if (read.error) continue;
    const parsed = ts.parseJsonConfigFileContent(
      read.config,
      ts.sys,
      path.dirname(cfgPath),
      undefined,
      cfgPath
    );
    if (parsed.projectReferences) {
      for (const ref of parsed.projectReferences) {
        let rp = ref.path;
        if (fs.existsSync(rp) && fs.statSync(rp).isDirectory()) {
          rp = path.join(rp, "tsconfig.json");
        }
        queue.push(path.resolve(rp));
      }
    }
    if (parsed.fileNames.length > 0) {
      concrete.push({ cfgPath, parsed });
    }
  }
  return concrete;
}

function findSymbolOffset(sourceText, oneBasedLine, symbolName) {
  const lines = sourceText.split(/\r?\n/);
  if (oneBasedLine < 1 || oneBasedLine > lines.length) {
    throw new Error(`Line ${oneBasedLine} out of range (1..${lines.length})`);
  }
  let offset = 0;
  for (let i = 0; i < oneBasedLine - 1; i++) {
    offset += lines[i].length + 1;
  }
  const lineText = lines[oneBasedLine - 1];
  const re = new RegExp(`\\b${symbolName.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}\\b`);
  const m = re.exec(lineText);
  if (!m) {
    throw new Error(`Symbol "${symbolName}" not found on line ${oneBasedLine}: ${lineText}`);
  }
  return offset + m.index;
}

function isImportDecl(ts, node) {
  let cur = node;
  while (cur) {
    if (ts.isImportDeclaration(cur) || ts.isImportSpecifier(cur)) {
      return true;
    }
    cur = cur.parent;
  }
  return false;
}

function findTokenAtPosition(ts, sourceFile, pos) {
  let best = sourceFile;
  function visit(node) {
    if (pos >= node.getStart(sourceFile) && pos < node.getEnd()) {
      best = node;
      ts.forEachChild(node, visit);
    }
  }
  visit(sourceFile);
  return best;
}

function isCallSite(ts, node) {
  let cur = node;
  while (cur && cur.parent) {
    if (ts.isCallExpression(cur.parent) && cur.parent.expression === cur) return true;
    if (ts.isPropertyAccessExpression(cur.parent) && cur.parent.name === cur) {
      cur = cur.parent;
      continue;
    }
    break;
  }
  return false;
}

function relPosix(repoAbs, fileAbs) {
  return path.relative(repoAbs, path.resolve(fileAbs)).split(path.sep).join("/");
}

function main() {
  const args = parseArgs(process.argv);
  const repoAbs = path.resolve(args.repo);
  const targetAbs = path.resolve(repoAbs, args.file);
  const ts = loadTypeScript(repoAbs);

  const rawConfigs =
    args.tsconfigs.length > 0
      ? args.tsconfigs.map((c) => path.resolve(repoAbs, c))
      : discoverTsconfigs(repoAbs);
  const projects = expandConfigList(ts, rawConfigs);

  const targetText = fs.readFileSync(targetAbs, "utf8");
  const targetOffset = findSymbolOffset(targetText, args.line, args.symbol);
  const targetRel = relPosix(repoAbs, targetAbs);

  const sites = new Map(); // key "rel:line" -> metadata
  let projectsChecked = 0;

  for (const { cfgPath, parsed } of projects) {
    const fileSet = new Set(parsed.fileNames.map((f) => path.resolve(f)));
    // Only spin up a LanguageService for projects that include the target file (directly or via module graph).
    const host = {
      getScriptFileNames: () => parsed.fileNames,
      getScriptVersion: () => "1",
      getScriptSnapshot: (fn) => {
        try {
          return ts.ScriptSnapshot.fromString(fs.readFileSync(fn, "utf8"));
        } catch {
          return undefined;
        }
      },
      getCurrentDirectory: () => path.dirname(cfgPath),
      getCompilationSettings: () => parsed.options,
      getDefaultLibFileName: (opts) => ts.getDefaultLibFilePath(opts),
      fileExists: ts.sys.fileExists,
      readFile: ts.sys.readFile,
      readDirectory: ts.sys.readDirectory,
      directoryExists: ts.sys.directoryExists,
      getDirectories: ts.sys.getDirectories,
      realpath: ts.sys.realpath,
    };

    const ls = ts.createLanguageService(host, ts.createDocumentRegistry());
    const program = ls.getProgram();
    if (!program) continue;
    const targetSf = program.getSourceFile(targetAbs);
    if (!targetSf && !fileSet.has(targetAbs)) continue;
    projectsChecked++;

    const refGroups = ls.findReferences(targetAbs, targetOffset) || [];
    for (const grp of refGroups) {
      for (const ref of grp.references) {
        if (ref.isDefinition) continue;
        const refAbs = path.resolve(ref.fileName);
        const rel = relPosix(repoAbs, refAbs);
        if (rel.startsWith("..") || rel.includes("node_modules/")) continue;
        const sf = program.getSourceFile(refAbs);
        if (!sf) continue;
        const lc = sf.getLineAndCharacterOfPosition(ref.textSpan.start);
        const lineNum = lc.line + 1;
        if (rel === targetRel && lineNum === args.line) continue;

        const tok = findTokenAtPosition(ts, sf, ref.textSpan.start);
        if (!args.includeImports && isImportDecl(ts, tok)) continue;
        if (args.callsOnly && !isCallSite(ts, tok)) continue;

        const key = `${rel}:${lineNum}`;
        if (!sites.has(key)) {
          const lineText = sf.text.split(/\r?\n/)[lc.line] || "";
          sites.set(key, {
            file: rel,
            line: lineNum,
            column: lc.character + 1,
            is_call: isCallSite(ts, tok),
            snippet: lineText.trim().slice(0, 120),
          });
        }
      }
    }
  }

  const sorted = [...sites.values()].sort((a, b) =>
    a.file === b.file ? a.line - b.line : a.file.localeCompare(b.file)
  );
  console.log(
    JSON.stringify(
      {
        ok: true,
        typescript_version: ts.version,
        repo: repoAbs,
        target: { file: targetRel, line: args.line, symbol: args.symbol },
        projects_checked: projectsChecked,
        total_unique_lines: sorted.length,
        references: sorted,
      },
      null,
      2
    )
  );
}

main();
