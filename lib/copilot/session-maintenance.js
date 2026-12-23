#!/usr/bin/env node
// session-maintenance.js — Copilot session maintenance algorithms ported from
// SessionMaintenance.ps1 (Repair-CopilotSessionEvents, Compress-CopilotSession,
// Merge-CopilotSession). Invoked by the copilot-session-maintenance bash wrapper.
//
// Node is used here (rather than bash+jq) because these operations require
// stateful reordering and synthesis of a JSONL event stream, which Node handles
// reliably. Node is always available where the Copilot CLI runs.
//
// Usage:
//   session-maintenance.js repair-events <sessionDir> [--no-backup]
//   session-maintenance.js compress <sessionDir> [--keep N] [--no-backup]
//   session-maintenance.js merge <newDir> <srcDir1> <srcDir2> [srcDirN...]
'use strict';

const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const childProcess = require('child_process');

const workspaceYamlHelper = path.join(__dirname, 'workspace-yaml.sh');

// uuidv4 — random UUID compatible with older Node (no crypto.randomUUID).
function uuidv4() {
    const b = crypto.randomBytes(16);
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    const h = b.toString('hex');
    return `${h.slice(0, 8)}-${h.slice(8, 12)}-${h.slice(12, 16)}-${h.slice(16, 20)}-${h.slice(20)}`;
}

function optionalStat(file) {
    try {
        return fs.lstatSync(file);
    } catch (err) {
        if (err.code === 'ENOENT') return null;
        throw err;
    }
}

function artifactStat(file) {
    const stat = fs.lstatSync(file);
    if (stat.isSymbolicLink() || (!stat.isFile() && !stat.isDirectory())) {
        throw new Error('Unsupported artifact (links and special files are not allowed): ' + file);
    }
    fs.accessSync(file, fs.constants.R_OK);
    return stat;
}

function fileHash(file) {
    if (!artifactStat(file).isFile()) throw new Error('Expected a regular file: ' + file);
    return crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');
}

// Freeze the complete copy plan before creating a destination. Case-only names
// remain distinct on Linux, but must still have compatible types and contents.
function mergeArtifacts(srcDirs) {
    const entries = new Map();
    const folded = new Map();
    function visit(dir, relative) {
        const src = path.join(dir, relative);
        const stat = artifactStat(src);
        const entry = { src, relative, directory: stat.isDirectory(),
            hash: stat.isFile() ? fileHash(src) : null };
        const key = relative.toLowerCase();
        const previous = folded.get(key);
        if (previous && (previous.directory !== entry.directory ||
            (!entry.directory && previous.hash !== entry.hash))) {
            throw new Error('Conflicting merge artifact: ' + relative + ' (' +
                previous.src + ' and ' + src + ')');
        }
        folded.set(key, entry);
        if (!entries.has(relative)) entries.set(relative, entry);
        if (entry.directory) {
            for (const name of fs.readdirSync(src)) {
                const child = path.join(relative, name);
                if (child === path.join('rewind-snapshots', 'index.json') ||
                    child === path.join('checkpoints', 'index.md')) continue;
                if (child.toLowerCase() === path.join('checkpoints', 'index.md')) {
                    throw new Error('Unsupported case-only checkpoint index path: ' + child);
                }
                visit(dir, child);
            }
        }
    }
    for (const dir of srcDirs) {
        for (const sub of ['files', 'research', 'rewind-snapshots', 'checkpoints']) {
            const src = path.join(dir, sub);
            if (!optionalStat(src)) continue;
            if (!artifactStat(src).isDirectory()) throw new Error('Expected artifact directory: ' + src);
            visit(dir, sub);
        }
    }
    return Array.from(entries.values());
}

function copyArtifacts(entries, newDir) {
    for (const entry of entries) {
        const dest = path.join(newDir, entry.relative);
        if (entry.directory) fs.mkdirSync(dest, { recursive: true });
        else fs.copyFileSync(entry.src, dest, fs.constants.COPYFILE_EXCL);
    }
}

function verifyArtifacts(entries, newDir) {
    for (const entry of entries) {
        const dest = path.join(newDir, entry.relative);
        const stat = artifactStat(dest);
        if (stat.isDirectory() !== entry.directory ||
            (!entry.directory && fileHash(dest) !== entry.hash)) {
            throw new Error('Merged artifact verification failed: ' + entry.relative);
        }
    }
}

// removeRecursive — recursive removal compatible with Node 12 (no fs.rmSync).
// Symlinks are unlinked rather than followed.
function removeRecursive(target) {
    const stat = fs.lstatSync(target);
    if (!stat.isDirectory() || stat.isSymbolicLink()) {
        fs.unlinkSync(target);
        return;
    }
    for (const entry of fs.readdirSync(target)) {
        removeRecursive(path.join(target, entry));
    }
    fs.rmdirSync(target);
}

function readLines(file) {
    if (!fs.existsSync(file)) return [];
    const text = fs.readFileSync(file, 'utf8');
    if (text.length === 0) return [];
    return text.replace(/\r?\n$/, '').split(/\r?\n/);
}

function writeFileAtomic(file, content) {
    const tmp = file + '.tmp.' + process.pid + '.' + uuidv4().slice(0, 8);
    try {
        fs.writeFileSync(tmp, content, 'utf8');
        fs.renameSync(tmp, file);
    } catch (err) {
        try {
            if (fs.existsSync(tmp)) fs.unlinkSync(tmp);
        } catch (_) {
            // Best-effort temp cleanup.
        }
        throw err;
    }
}

function writeLines(file, lines) {
    writeFileAtomic(file, lines.join('\r\n') + '\r\n');
}

function parseEventLines(lines) {
    const parsed = [];
    let droppedMalformed = 0;
    for (let i = 0; i < lines.length; i++) {
        const raw = lines[i];
        if (raw.trim() === '') continue;
        try {
            const json = JSON.parse(raw);
            if (!json || typeof json !== 'object' || Array.isArray(json) || typeof json.type !== 'string') {
                droppedMalformed++;
                continue;
            }
            const toolRequests = (json.type === 'assistant.message' && json.data &&
                Array.isArray(json.data.toolRequests))
                ? json.data.toolRequests.map(t => t && t.toolCallId).filter(Boolean)
                : [];
            parsed.push({
                idx: i,
                type: json.type,
                toolCallId: json.data && json.data.toolCallId,
                toolRequests,
                raw,
                json,
            });
        } catch (err) {
            droppedMalformed++;
        }
    }
    return { parsed, droppedMalformed };
}

// repairEvents — port of Repair-CopilotSessionEvents. Takes raw JSONL lines and
// returns sanitized lines plus the malformed-line count.
function repairEvents(lines) {
    if (!lines || lines.length === 0) return { lines: lines || [], droppedMalformed: 0 };

    const parseResult = parseEventLines(lines);
    let droppedInvalid = 0;
    const parsed = parseResult.parsed.filter(ev => {
        if (ev.json.id === '' ||
            (ev.type === 'tool.execution_complete' && ev.json.data && ev.json.data.model === 'unknown')) {
            droppedInvalid++;
            return false;
        }
        return ev.type !== 'session.error' && ev.type !== 'session.warning';
    });

    const requestMap = {}; // toolCallId -> assistant.message index
    for (let i = 0; i < parsed.length; i++) {
        if (parsed[i].type === 'assistant.message') {
            for (const tid of parsed[i].toolRequests) requestMap[tid] = i;
        }
    }

    const completeMap = {}; // toolCallId -> [indices]
    const startMap = {};
    for (let i = 0; i < parsed.length; i++) {
        const ev = parsed[i];
        if (ev.type === 'tool.execution_complete' && ev.toolCallId) {
            if (!completeMap[ev.toolCallId]) completeMap[ev.toolCallId] = [];
            completeMap[ev.toolCallId].push(i);
        }
        if (ev.type === 'tool.execution_start' && ev.toolCallId) {
            if (!startMap[ev.toolCallId]) startMap[ev.toolCallId] = [];
            startMap[ev.toolCallId].push(i);
        }
    }

    // Orphaned tool events: complete/start appearing before their request.
    const relocate = new Set();
    for (const tid of Object.keys(requestMap)) {
        const reqIdx = requestMap[tid];
        for (const ci of (completeMap[tid] || [])) if (ci < reqIdx) relocate.add(ci);
        for (const si of (startMap[tid] || [])) if (si < reqIdx) relocate.add(si);
    }

    const outputEntries = [];
    for (let i = 0; i < parsed.length; i++) {
        const ev = parsed[i];
        if (relocate.has(i)) continue;
        outputEntries.push(ev);
        if (ev.type === 'assistant.message' && ev.toolRequests.length > 0) {
            for (const tid of ev.toolRequests) {
                for (const si of (startMap[tid] || [])) if (relocate.has(si)) outputEntries.push(parsed[si]);
                for (const ci of (completeMap[tid] || [])) if (relocate.has(ci)) outputEntries.push(parsed[ci]);
            }
        }
    }

    // Synthesize missing completions using retained parsed objects (no re-parsing).
    const finalRequestMap = {};
    const finalCompleteSet = new Set();
    for (let i = 0; i < outputEntries.length; i++) {
        const j = outputEntries[i].json;
        if (j.type === 'assistant.message' && j.data && j.data.toolRequests) {
            for (const req of j.data.toolRequests) finalRequestMap[req.toolCallId] = i;
        }
        if (j.type === 'tool.execution_complete' && j.data && j.data.toolCallId) {
            finalCompleteSet.add(j.data.toolCallId);
        }
    }

    const missing = Object.keys(finalRequestMap).filter(tid => !finalCompleteSet.has(tid));
    if (missing.length > 0) {
        const insertions = [];
        for (const tid of missing) {
            const assistIdx = finalRequestMap[tid];
            const assistJson = outputEntries[assistIdx].json;
            const interactionId = assistJson.data && assistJson.data.interactionId;
            const model = (assistJson.data && assistJson.data.model && assistJson.data.model !== 'unknown')
                ? assistJson.data.model : 'claude-sonnet-4';
            for (let j = assistIdx + 1; j < outputEntries.length; j++) {
                const ej = outputEntries[j].json;
                if (ej.type === 'assistant.turn_end') {
                    const synth = {
                        type: 'tool.execution_complete',
                        id: uuidv4(),
                        timestamp: ej.timestamp,
                        data: {
                            toolCallId: tid,
                            model,
                            interactionId,
                            success: true,
                            result: { content: '[Session repair: tool execution data unavailable]' },
                        },
                    };
                    insertions.push({ insertBefore: j, entry: { raw: JSON.stringify(synth), json: synth } });
                    break;
                }
            }
        }
        insertions.sort((a, b) => b.insertBefore - a.insertBefore);
        for (const ins of insertions) outputEntries.splice(ins.insertBefore, 0, ins.entry);
    }

    return {
        lines: outputEntries.map(e => e.raw),
        entries: outputEntries,
        droppedMalformed: parseResult.droppedMalformed + droppedInvalid
    };
}

function assertValidSession(lines, description, entries) {
    if (!lines || lines.length === 0) {
        throw new Error(description + ' contains no valid events.');
    }
    let hasSessionStart = false;
    if (entries) {
        for (let i = 0; i < entries.length; i++) {
            if (entries[i].json.type === 'session.start') hasSessionStart = true;
        }
    } else {
        for (const line of lines) {
            const event = JSON.parse(line);
            if (event.type === 'session.start') hasSessionStart = true;
        }
    }
    if (!hasSessionStart) {
        throw new Error(description + ' contains no valid session.start event.');
    }
}

function reportMalformed(count) {
    if (count > 0) {
        process.stderr.write(`Dropped ${count} malformed JSONL line${count === 1 ? '' : 's'}.\n`);
    }
}

function backup(file, noBackup) {
    if (noBackup || !fs.existsSync(file)) return null;
    let dest = file + '.bak';
    if (fs.existsSync(dest)) {
        let n = 1;
        while (fs.existsSync(file + '.bak.' + n)) n++;
        dest = file + '.bak.' + n;
    }
    fs.copyFileSync(file, dest);
    return dest;
}

function cmdRepairEvents(dir, noBackup) {
    const events = path.join(dir, 'events.jsonl');
    const lines = readLines(events);
    if (lines.length === 0) { process.stderr.write('No events to repair.\n'); return; }
    const result = repairEvents(lines);
    assertValidSession(result.lines, 'Session', result.entries);
    backup(events, noBackup);
    writeLines(events, result.lines);
    reportMalformed(result.droppedMalformed);
    process.stderr.write(`Wrote ${result.lines.length} events (was ${lines.length}).\n`);
}

function cmdCompress(dir, keep, noBackup) {
    const events = path.join(dir, 'events.jsonl');
    const lines = readLines(events);
    if (lines.length === 0) { process.stderr.write('No events.jsonl found.\n'); return; }

    const inputResult = repairEvents(lines);
    assertValidSession(inputResult.lines, 'Session', inputResult.entries);
    const repairedLines = inputResult.lines;
    const repairedEntries = inputResult.entries;
    const userIndices = [];
    let sessionStartIndex = -1;
    const eventIds = new Array(repairedLines.length);
    for (let i = 0; i < repairedEntries.length; i++) {
        const j = repairedEntries[i].json;
        eventIds[i] = j.id;
        if (j.type === 'user.message') userIndices.push(i);
        else if (j.type === 'session.start') sessionStartIndex = i;
    }
    if (userIndices.length <= keep) {
        if (repairedLines.length !== lines.length ||
            repairedLines.some((line, index) => line !== lines[index])) {
            backup(events, noBackup);
            writeLines(events, repairedLines);
        }
        reportMalformed(inputResult.droppedMalformed);
        process.stderr.write(`Session has only ${userIndices.length} conversations, no compaction needed.\n`);
        return;
    }
    const cutIndex = userIndices[userIndices.length - keep];
    const output = [];
    const keptEventIds = new Set();
    if (sessionStartIndex >= 0) {
        output.push(repairedLines[sessionStartIndex]);
        if (eventIds[sessionStartIndex]) keptEventIds.add(eventIds[sessionStartIndex]);
    }
    for (let i = cutIndex; i < repairedLines.length; i++) {
        if (i === sessionStartIndex) continue;
        output.push(repairedLines[i]);
        if (eventIds[i]) keptEventIds.add(eventIds[i]);
    }

    // Clean up rewind-snapshots referencing deleted events.
    const snapIndex = path.join(dir, 'rewind-snapshots', 'index.json');
    let filteredSnapshotIndex = null;
    if (fs.existsSync(snapIndex)) {
        const index = JSON.parse(fs.readFileSync(snapIndex, 'utf8'));
        if (index.snapshots) {
            const filtered = index.snapshots.filter(s => !s.eventId || keptEventIds.has(s.eventId));
            filteredSnapshotIndex = JSON.stringify({ version: 1, snapshots: filtered }, null, 2);
        }
    }

    const outputResult = repairEvents(output);
    assertValidSession(outputResult.lines, 'Compacted session');
    backup(events, noBackup);
    if (filteredSnapshotIndex !== null) backup(snapIndex, noBackup);
    const eventsTmp = events + '.tmp.' + process.pid + '.' + uuidv4().slice(0, 8);
    const snapTmp = filteredSnapshotIndex !== null
        ? snapIndex + '.tmp.' + process.pid + '.' + uuidv4().slice(0, 8)
        : null;
    try {
        fs.writeFileSync(eventsTmp, outputResult.lines.join('\r\n') + '\r\n', 'utf8');
        if (snapTmp !== null) {
            fs.writeFileSync(snapTmp, filteredSnapshotIndex, 'utf8');
        }
        fs.renameSync(eventsTmp, events);
        if (snapTmp !== null) {
            fs.renameSync(snapTmp, snapIndex);
        }
    } catch (err) {
        try { if (fs.existsSync(eventsTmp)) fs.unlinkSync(eventsTmp); } catch (_) {}
        try { if (snapTmp !== null && fs.existsSync(snapTmp)) fs.unlinkSync(snapTmp); } catch (_) {}
        throw err;
    }
    reportMalformed(inputResult.droppedMalformed + outputResult.droppedMalformed);
    process.stderr.write(`Compacted: ${lines.length} -> ${outputResult.lines.length} events ` +
        `(kept last ${keep} conversations).\n`);
}

function firstEventTimestamp(lines) {
    const first = lines[0];
    if (!first) return null;
    try { return new Date(JSON.parse(first).timestamp).getTime(); } catch { return null; }
}

function runWorkspaceYaml(args, expectedFailure) {
    const result = childProcess.spawnSync('bash', [workspaceYamlHelper].concat(args), { encoding: 'utf8' });
    if (result.error) throw result.error;
    if (result.status !== 0 && !expectedFailure) {
        throw new Error((result.stderr || 'workspace.yaml helper failed').trim());
    }
    return result;
}

function workspaceGet(file, key) {
    return runWorkspaceYaml(['get', file, key], false).stdout;
}

function workspaceHas(file, key) {
    return runWorkspaceYaml(['has', file, key], true).status === 0;
}

function workspaceSetStrings(file, values) {
    const args = ['set-string', file];
    for (const key of Object.keys(values)) args.push(key, values[key]);
    runWorkspaceYaml(args, false);
}

function workspaceSetRaw(file, values) {
    const args = ['set-raw', file];
    for (const key of Object.keys(values)) args.push(key, values[key]);
    runWorkspaceYaml(args, false);
}

function checkpointBody(dir, reference) {
    const parts = reference.split(/[\\/]/);
    if (path.isAbsolute(reference) || reference.includes(':') ||
        parts.some(p => p === '' || p === '.' || p === '..' || /[. ]$/.test(p)) ||
        /^\[.*\]\(.*\)$/.test(reference) || /[`<>]/.test(reference) ||
        (parts.length === 1 && parts[0].toLowerCase() === 'index.md')) {
        throw new Error('Unsupported checkpoint body reference: ' + reference);
    }
    let file = path.join(dir, 'checkpoints');
    for (const part of parts) {
        if (!artifactStat(file).isDirectory()) {
            throw new Error('Checkpoint body parent is not a directory: ' + file);
        }
        file = path.join(file, part);
    }
    fileHash(file);
    return file;
}

function readCheckpointRows(dir) {
    const file = path.join(dir, 'checkpoints', 'index.md');
    if (!optionalStat(file)) return [];
    fileHash(file);
    const lines = readLines(file);
    const rows = [];
    let recognized = false;
    for (const line of lines) {
        if (/^\|\s*#\s*\|\s*Title\s*\|\s*File\s*\|\s*$/i.test(line)) {
            recognized = true;
            continue;
        }
        if (/^\|\s*:?-+:?\s*\|\s*:?-+:?\s*\|\s*:?-+:?\s*\|\s*$/.test(line)) continue;
        if (!/^\s*\|/.test(line)) continue;
        const match = /^\|\s*\d+\s*\|[^|]*\|([^|]+)\|\s*$/.exec(line);
        if (!match || !match[1].trim()) {
            throw new Error('Unsupported checkpoint index row in ' + file +
                ': expected # | Title | File with a plain relative path.');
        }
        const reference = match[1].trim();
        checkpointBody(dir, reference);
        rows.push({ line, reference });
        recognized = true;
    }
    if (!recognized && lines.some(line => line.trim())) {
        throw new Error('Unsupported checkpoint index format: ' + file);
    }
    return rows;
}

function cmdMerge(newDir, srcDirs) {
    if (srcDirs.length < 2) { process.stderr.write('At least two sessions are required to merge.\n'); process.exit(1); }

    const artifacts = mergeArtifacts(srcDirs);
    const sessions = srcDirs.map(d => {
        const wsFile = path.join(d, 'workspace.yaml');
        const ws = fs.readFileSync(wsFile, 'utf8');
        const eventResult = repairEvents(readLines(path.join(d, 'events.jsonl')));
        assertValidSession(eventResult.lines, 'Source session ' + path.basename(d));
        return {
            dir: d,
            ws,
            wsFile,
            updated: workspaceGet(wsFile, 'updated_at'),
            cwd: workspaceGet(wsFile, 'cwd'),
            repairedEvents: eventResult.lines,
            droppedMalformed: eventResult.droppedMalformed,
            checkpoints: readCheckpointRows(d),
        };
    });

    // Validate a single working directory (case-insensitive).
    const cwds = [...new Set(sessions.map(s => (s.cwd || '').toLowerCase()))];
    if (cwds.length > 1) {
        process.stderr.write('Cannot merge sessions from different directories.\n');
        process.exit(1);
    }

    // Order sessions by earliest event timestamp.
    const ordered = [...sessions].sort((a, b) =>
        (firstEventTimestamp(a.repairedEvents) || 0) - (firstEventTimestamp(b.repairedEvents) || 0));

    const newId = path.basename(newDir);
    const skipLifecycle = new Set(['session.shutdown', 'session.resume', 'session.error', 'session.warning',
        'session.compaction_start', 'session.compaction_complete', 'session.truncation',
        'session.context_changed', 'abort']);
    let isFirst = true;
    const outLines = [];
    for (const s of ordered) {
        for (const line of s.repairedEvents) {
            const evt = JSON.parse(line);
            if (evt.type === 'session.start') {
                if (isFirst) {
                    evt.data.sessionId = newId;
                    evt.id = uuidv4();
                    outLines.push(JSON.stringify(evt));
                    isFirst = false;
                }
                continue;
            }
            if (skipLifecycle.has(evt.type)) continue;
            outLines.push(line);
        }
    }
    const mergedEventResult = repairEvents(outLines);
    assertValidSession(mergedEventResult.lines, 'Merged session');

    const snapshotIndexes = [];
    for (const s of sessions) {
        const idxFile = path.join(s.dir, 'rewind-snapshots', 'index.json');
        if (optionalStat(idxFile)) {
            fileHash(idxFile);
            snapshotIndexes.push(JSON.parse(fs.readFileSync(idxFile, 'utf8')));
        } else snapshotIndexes.push(null);
    }

    if (optionalStat(newDir)) {
        throw new Error('Merge destination already exists: ' + newDir);
    }
    fs.mkdirSync(newDir);
    ownedMergeDestination = newDir;

    for (const sub of ['checkpoints', 'files', 'research', 'rewind-snapshots',
        path.join('rewind-snapshots', 'backups')]) {
        fs.mkdirSync(path.join(newDir, sub), { recursive: true });
    }
    const newEvents = path.join(newDir, 'events.jsonl');
    writeLines(newEvents, mergedEventResult.lines);

    // Merge checkpoints/index.md.
    const byUpdated = [...sessions].sort((a, b) => (a.updated || '').localeCompare(b.updated || ''));
    const checkpointRows = [];
    for (const s of byUpdated) {
        checkpointRows.push(...s.checkpoints);
    }
    let n = 1;
    const renumbered = checkpointRows.map(r => r.line.replace(/^\|\s*\d+/, `| ${n++}`));
    const header = ['# Checkpoint History',
        'Checkpoints are listed in chronological order. Checkpoint 1 is the oldest, higher numbers are more recent.',
        '', '| # | Title | File |', '|---|-------|------|'];
    const checkpointIndex = path.join(newDir, 'checkpoints', 'index.md');
    const checkpointText = header.concat(renumbered).join('\n') + '\n';
    fs.writeFileSync(checkpointIndex, checkpointText, 'utf8');

    // Merge rewind-snapshots.
    const snapshots = [];
    for (let sessionIndex = 0; sessionIndex < sessions.length; sessionIndex++) {
        const idx = snapshotIndexes[sessionIndex];
        if (idx && idx.snapshots) snapshots.push(...idx.snapshots);
    }
    snapshots.sort((a, b) => new Date(a.timestamp).getTime() - new Date(b.timestamp).getTime());
    fs.writeFileSync(path.join(newDir, 'rewind-snapshots', 'index.json'),
        JSON.stringify({ version: 1, snapshots }, null, 2), 'utf8');

    copyArtifacts(artifacts, newDir);

    // Workspace metadata from the most recently updated session.
    const primary = [...sessions].sort((a, b) => (b.updated || '').localeCompare(a.updated || ''))[0];
    const now = new Date().toISOString();
    const names = byUpdated
        .map(s => workspaceGet(s.wsFile, 'name') || workspaceGet(s.wsFile, 'summary'))
        .filter(x => x && x !== '(no summary)');
    const mergedSummary = [...new Set(names)].join(' + ') || 'merged session';

    const newWorkspace = path.join(newDir, 'workspace.yaml');
    fs.writeFileSync(newWorkspace, primary.ws, 'utf8');
    const stringUpdates = {};
    if (workspaceHas(primary.wsFile, 'name')) stringUpdates.name = mergedSummary;
    if (workspaceHas(primary.wsFile, 'summary')) stringUpdates.summary = mergedSummary;
    if (!workspaceHas(primary.wsFile, 'name') && !workspaceHas(primary.wsFile, 'summary')) {
        stringUpdates.name = mergedSummary;
    }
    if (Object.keys(stringUpdates).length > 0) workspaceSetStrings(newWorkspace, stringUpdates);
    workspaceSetRaw(newWorkspace, { id: newId, updated_at: now });
    if (workspaceHas(primary.wsFile, 'summary_count')) {
        workspaceSetRaw(newWorkspace, { summary_count: '0' });
    }
    fs.writeFileSync(path.join(newDir, 'vscode.metadata.json'), '{}', 'utf8');

    // Merge plan.md.
    const plans = [];
    for (const s of byUpdated) {
        const pf = path.join(s.dir, 'plan.md');
        if (fs.existsSync(pf)) {
            const c = fs.readFileSync(pf, 'utf8').trim();
            if (c) plans.push(c);
        }
    }
    if (plans.length > 0) {
        fs.writeFileSync(path.join(newDir, 'plan.md'), plans.join('\n\n---\n\n'), 'utf8');
    }

    verifyArtifacts(artifacts, newDir);
    if (!artifactStat(checkpointIndex).isFile() ||
        fs.readFileSync(checkpointIndex, 'utf8') !== checkpointText) {
        throw new Error('Merged checkpoint index failed read-back verification.');
    }
    for (const row of checkpointRows) checkpointBody(newDir, row.reference);
    reportMalformed(sessions.reduce((total, session) => total + session.droppedMalformed, 0) +
        mergedEventResult.droppedMalformed);
    process.stdout.write(newId + '\n');
    ownedMergeDestination = null;
}

let ownedMergeDestination = null;

function main() {
    const [, , cmd, ...rest] = process.argv;
    switch (cmd) {
        case 'repair-events': {
            const dir = rest[0];
            const noBackup = rest.includes('--no-backup');
            cmdRepairEvents(dir, noBackup);
            break;
        }
        case 'compress': {
            const dir = rest[0];
            const keepIdx = rest.indexOf('--keep');
            const keepText = keepIdx >= 0 ? rest[keepIdx + 1] : '5';
            if (!/^[1-9][0-9]*$/.test(keepText || '')) {
                process.stderr.write('--keep requires a positive integer.\n');
                process.exit(2);
            }
            const keep = Number(keepText);
            if (!Number.isSafeInteger(keep)) {
                process.stderr.write('--keep requires a positive integer.\n');
                process.exit(2);
            }
            const noBackup = rest.includes('--no-backup');
            cmdCompress(dir, keep, noBackup);
            break;
        }
        case 'merge': {
            const newDir = rest[0];
            const srcDirs = rest.slice(1);
            cmdMerge(newDir, srcDirs);
            break;
        }
        default:
            process.stderr.write('Unknown command: ' + cmd + '\n');
            process.exit(2);
    }
}

try {
    main();
} catch (err) {
    process.stderr.write((err && err.message ? err.message : String(err)) + '\n');
    if (ownedMergeDestination !== null &&
        (fs.existsSync(ownedMergeDestination) || (() => {
            try { return fs.lstatSync(ownedMergeDestination).isSymbolicLink(); } catch (_) { return false; }
        })())) {
        try {
            removeRecursive(ownedMergeDestination);
        } catch (cleanupError) {
            process.stderr.write('Failed to remove partial merge destination: ' +
                (cleanupError && cleanupError.message ? cleanupError.message : String(cleanupError)) + '\n');
        }
    }
    process.exit(1);
}
