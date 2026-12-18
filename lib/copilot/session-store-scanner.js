#!/usr/bin/env node
'use strict';

// Single-pass Copilot session-store scanner (Node v12 compatible).
// Ported from Shmuelie.Copilot SessionStoreScanner / WorkspaceYaml / Sessions.ps1.
var fs = require('fs');
var path = require('path');
var sessionIdentity = require('./session-identity.js');

var WANTED_KEYS = {
    name: true,
    summary: true,
    cwd: true,
    branch: true,
    repository: true,
    created_at: true,
    updated_at: true
};

var EVENT_COUNT_BUF = Buffer.allocUnsafe(65536);

function decodeSingleQuoted(text) {
    var out = '';
    for (var i = 1; i < text.length; i++) {
        var ch = text.charAt(i);
        if (ch === "'") {
            if (text.charAt(i + 1) === "'") {
                out += "'";
                i++;
            } else {
                return { ok: true, value: out };
            }
        } else {
            out += ch;
        }
    }
    return { ok: false, value: '' };
}

function decodeDoubleQuoted(text) {
    var out = '';
    for (var i = 1; i < text.length; i++) {
        var ch = text.charAt(i);
        if (ch === '"') return { ok: true, value: out };
        if (ch !== '\\') {
            out += ch;
            continue;
        }
        i++;
        if (i >= text.length) return { ok: false, value: '' };
        var esc = text.charAt(i);
        if (esc === '"' || esc === '/' || esc === '\\') out += esc;
        else if (esc === '0') return { ok: false, value: '' };
        else if (esc === 'a') out += '\x07';
        else if (esc === 'b') out += '\b';
        else if (esc === 't') out += '\t';
        else if (esc === 'n') out += '\n';
        else if (esc === 'v') out += '\v';
        else if (esc === 'f') out += '\f';
        else if (esc === 'r') out += '\r';
        else if (esc === 'e') out += '\x1b';
        else if (esc === ' ') out += ' ';
        else if (esc === '_') out += '\u00a0';
        else if (esc === 'N') out += '\u0085';
        else if (esc === 'L') out += '\u2028';
        else if (esc === 'P') out += '\u2029';
        else if (esc === 'x' || esc === 'u' || esc === 'U') {
            var count = esc === 'x' ? 2 : (esc === 'u' ? 4 : 8);
            var hex = text.slice(i + 1, i + 1 + count);
            if (hex.length !== count || !/^[0-9a-fA-F]+$/.test(hex)) {
                return { ok: false, value: '' };
            }
            var cp = parseInt(hex, 16);
            if (cp > 0x10FFFF) return { ok: false, value: '' };
            out += String.fromCodePoint(cp);
            i += count;
        } else {
            return { ok: false, value: '' };
        }
    }
    return { ok: false, value: '' };
}

function leadingBlankLen(line) {
    var n = 0;
    while (n < line.length && (line.charAt(n) === ' ' || line.charAt(n) === '\t')) n++;
    return n;
}

function isBlankLine(line) {
    return leadingBlankLen(line) === line.length;
}

function splitLines(text) {
    var lines = [];
    var start = 0;
    var len = text.length;
    for (var i = 0; i < len; i++) {
        var c = text.charCodeAt(i);
        if (c === 13 || c === 10) {
            lines.push(text.slice(start, i));
            if (c === 13 && i + 1 < len && text.charCodeAt(i + 1) === 10) i++;
            start = i + 1;
        }
    }
    if (start < len) lines.push(text.slice(start));
    return lines;
}

function parseWorkspaceFields(text) {
    var fields = {};
    var lines = splitLines(text);
    var mappingRe = /^([ \t]*)([A-Za-z0-9_]+)[ \t]*:[ \t]*(.*)$/;
    var blockRe = /^([|>])([-+][1-9]?|[1-9][-+]?|)[ \t]*(#.*)?$/;

    for (var i = 0; i < lines.length; i++) {
        var m = mappingRe.exec(lines[i]);
        if (!m) continue;
        var indentLen = m[1].length;
        var key = m[2];
        var rawVal = m[3];
        var end = i + 1;
        var want = Boolean(WANTED_KEYS[key]) && fields[key] === undefined;

        var bm = blockRe.exec(rawVal);
        if (bm) {
            while (end < lines.length) {
                if (!isBlankLine(lines[end]) && leadingBlankLen(lines[end]) <= indentLen) break;
                end++;
            }
            if (want) {
                var style = bm[1];
                var mods = bm[2] || '';
                var chomp = mods.indexOf('+') >= 0 ? '+' : (mods.indexOf('-') >= 0 ? '-' : '');
                var expMatch = /[1-9]/.exec(mods);
                var explicitIndent = expMatch ? parseInt(expMatch[0], 10) : 0;
                var minIndent = 0;
                if (explicitIndent > 0) {
                    minIndent = indentLen + explicitIndent;
                } else {
                    for (var j = i + 1; j < end; j++) {
                        if (!isBlankLine(lines[j])) {
                            var lead = leadingBlankLen(lines[j]);
                            if (minIndent === 0 || lead < minIndent) minIndent = lead;
                        }
                    }
                }
                var val = '';
                var prev = '';
                for (var b = i + 1; b < end; b++) {
                    var bline = lines[b];
                    if (isBlankLine(bline)) bline = '';
                    else if (minIndent > 0) bline = bline.slice(minIndent);
                    if (b === i + 1) val = bline;
                    else if (style === '>' && prev !== '' && bline !== '') val += ' ' + bline;
                    else val += '\n' + bline;
                    prev = bline;
                }
                if (chomp !== '+') {
                    while (val.length > 0 && val.charAt(val.length - 1) === '\n') {
                        val = val.slice(0, -1);
                    }
                }
                fields[key] = val;
            }
            i = end - 1;
            continue;
        }

        var trimmed = rawVal.trim();
        var firstCh = trimmed.charAt(0);
        if (firstCh === "'" || firstCh === '"') {
            var decoder = firstCh === "'" ? decodeSingleQuoted : decodeDoubleQuoted;
            // Compute mapping boundary identical to _workspace_yaml_mapping.
            var boundaryScalar = rawVal;
            while (!decoder(boundaryScalar).ok && end < lines.length) {
                var nextLine = lines[end];
                if (!isBlankLine(nextLine) && leadingBlankLen(nextLine) <= indentLen) break;
                boundaryScalar += '\n' + nextLine;
                end++;
            }
            if (want) {
                var scalar = trimmed;
                for (var q = i + 1; q < lines.length; q++) {
                    if (decoder(scalar).ok) break;
                    var qline = lines[q];
                    if (qline !== '' && !/^\s/.test(qline)) break;
                    var qt = qline.trim();
                    if (scalar.endsWith('\\') && !scalar.endsWith('\\\\')) {
                        scalar = scalar.slice(0, -1) + qt;
                    } else if (qt === '') {
                        scalar += '\n';
                    } else if (scalar.endsWith('\n')) {
                        scalar += qt;
                    } else {
                        scalar += ' ' + qt;
                    }
                }
                var decoded = decoder(scalar);
                fields[key] = decoded.ok ? decoded.value : '';
            }
            i = end - 1;
            continue;
        }

        // Fast path for ordinary unquoted, comment-free plain scalars.
        if (want) {
            var plain = trimmed;
            if (plain.indexOf('#') >= 0) {
                if (/^\s*#/.test(plain)) {
                    plain = '';
                } else {
                    var cm = /^(.*\S)\s+#.*$/.exec(plain);
                    if (cm) plain = cm[1].trim();
                }
            }
            fields[key] = plain;
        }
    }
    return fields;
}

function parseTimestamp(value) {
    if (!value) return null;
    var m = /^(\d{4})-(\d{2})-(\d{2})(?:[Tt ](\d{2}):(\d{2})(?::(\d{2})(?:\.(\d{1,9}))?)?(?:([Zz])|([+-])(\d{2}):(\d{2}))?)?$/.exec(value);
    if (!m) return null;
    var year = parseInt(m[1], 10);
    var month = parseInt(m[2], 10);
    var day = parseInt(m[3], 10);
    var hour = m[4] !== undefined ? parseInt(m[4], 10) : 0;
    var minute = m[5] !== undefined ? parseInt(m[5], 10) : 0;
    var second = m[6] !== undefined ? parseInt(m[6], 10) : 0;
    var frac = m[7] || '';
    var zFlag = m[8];
    var offSign = m[9];
    var offHour = m[10] !== undefined ? parseInt(m[10], 10) : 0;
    var offMin = m[11] !== undefined ? parseInt(m[11], 10) : 0;

    if (month < 1 || month > 12 || day < 1 || day > 31 ||
        hour > 23 || minute > 59 || second > 59 || offHour > 23 || offMin > 59) {
        return null;
    }

    var nanos = frac ? parseInt((frac + '000000000').slice(0, 9), 10) : 0;
    var sec;
    if (zFlag || offSign) {
        var utc = new Date(Date.UTC(year, month - 1, day, hour, minute, second));
        if (utc.getUTCFullYear() !== year || utc.getUTCMonth() !== month - 1 || utc.getUTCDate() !== day) {
            return null;
        }
        var offsetSec = offSign ? (offSign === '+' ? 1 : -1) * (offHour * 3600 + offMin * 60) : 0;
        sec = Math.floor(utc.getTime() / 1000) - offsetSec;
    } else {
        var local = new Date(year, month - 1, day, hour, minute, second, 0);
        if (local.getFullYear() !== year || local.getMonth() !== month - 1 || local.getDate() !== day) {
            return null;
        }
        sec = Math.floor(local.getTime() / 1000);
    }
    return { sec: sec, nanos: nanos };
}

function timestampBefore(left, right) {
    return left.sec < right.sec || (left.sec === right.sec && left.nanos < right.nanos);
}

function compileGlob(pattern) {
    var src = '^';
    for (var i = 0; i < pattern.length; i++) {
        var c = pattern.charAt(i);
        if (c === '*') {
            src += '[\\s\\S]*';
        } else if (c === '?') {
            src += '[\\s\\S]';
        } else if (c === '[') {
            var close = pattern.indexOf(']', i + 1);
            if (close > i + 1) {
                var body = pattern.slice(i + 1, close);
                if (body.charAt(0) === '!') body = '^' + body.slice(1);
                src += '[' + body.replace(/\\/g, '\\\\') + ']';
                i = close;
            } else {
                src += '\\[';
            }
        } else if (/[.+^${}()|\\]/.test(c)) {
            src += '\\' + c;
        } else {
            src += c;
        }
    }
    src += '$';
    return new RegExp(src, 'i');
}

function countNewlines(filePath) {
    var fd = fs.openSync(filePath, 'r');
    var count = 0;
    try {
        while (true) {
            var n = fs.readSync(fd, EVENT_COUNT_BUF, 0, EVENT_COUNT_BUF.length, null);
            if (n === 0) break;
            for (var i = 0; i < n; i++) {
                if (EVENT_COUNT_BUF[i] === 0x0A) count++;
            }
        }
    } finally {
        fs.closeSync(fd);
    }
    return count;
}

function sanitizeDisplay(value) {
    if (!value) return '';
    return value.replace(/[\x00-\x1f\x7f]/g, ' ');
}

function sessionInScope(cwd, repository, branch, scope) {
    if (scope.repository && repository &&
        repository.toLowerCase() !== scope.repository.toLowerCase()) {
        return false;
    }
    if (scope.branch && branch && branch !== scope.branch) {
        return false;
    }
    if (scope.repository && scope.branch && repository && branch) {
        return true;
    }
    return cwd === scope.cwd;
}

function scanSessions(opts) {
    var stateDir = opts.stateDir;
    var stateReal;
    try {
        stateReal = fs.realpathSync(stateDir);
    } catch (_) {
        return [];
    }
    var statePrefix = stateReal.endsWith(path.sep) ? stateReal : stateReal + path.sep;

    var entries;
    if (opts.onlyId) {
        entries = [opts.onlyId];
    } else {
        try {
            entries = fs.readdirSync(stateDir);
        } catch (_) {
            return [];
        }
    }

    var idGlobRe = opts.idGlob ? compileGlob(opts.idGlob) : null;
    var repoRe = opts.repository ? compileGlob(opts.repository) : null;
    var branchRe = opts.branch ? compileGlob(opts.branch) : null;
    var cwdRe = opts.recordedCwd ? compileGlob(opts.recordedCwd) : null;
    var summaryRe = opts.summary ? compileGlob(opts.summary) : null;
    var beforeTs = opts.before ? parseTimestamp(opts.before) : null;
    var ageCutoffTs = opts.ageCutoff || null;
    var scope = {
        cwd: opts.scopeCwd || '',
        repository: opts.scopeRepository || '',
        branch: opts.scopeBranch || ''
    };
    var useImplicitScope = !opts.all && !opts.onlyId && !opts.recordedCwd;
    var originCache = {};
    var rows = [];

    for (var i = 0; i < entries.length; i++) {
        var id = entries[i];
        if (!id || id === '.' || id === '..' || /[\/\\]/.test(id)) continue;
        var candidate = path.join(stateDir, id);
        var resolved;
        try {
            resolved = fs.realpathSync(candidate);
        } catch (_) {
            continue;
        }
        if (!resolved.startsWith(statePrefix)) continue;
        var dirStat;
        try {
            dirStat = fs.statSync(resolved);
        } catch (_) {
            continue;
        }
        if (!dirStat.isDirectory()) continue;

        var ws = path.join(resolved, 'workspace.yaml');
        var wsText;
        try {
            wsText = fs.readFileSync(ws, 'utf8');
        } catch (_) {
            continue;
        }

        var fields = parseWorkspaceFields(wsText);
        var sCwd = fields.cwd || '';
        var sUpdated = fields.updated_at || '';
        var sCreated = fields.created_at || '';
        var sBranch = fields.branch || '';
        var sRepo = fields.repository || '';
        var name = sanitizeDisplay(fields.name || '');
        var summaryVal = sanitizeDisplay(fields.summary || '');
        var display = name || summaryVal || '(no summary)';

        var malformed = false;
        if (sCreated && !parseTimestamp(sCreated)) {
            process.stderr.write("Error: Session '" + id + "' has invalid created_at in '" + ws + "'.\n");
            malformed = true;
        }
        var updatedTs = null;
        if (sUpdated) {
            updatedTs = parseTimestamp(sUpdated);
            if (!updatedTs) {
                process.stderr.write("Error: Session '" + id + "' has invalid updated_at in '" + ws + "'.\n");
                malformed = true;
            }
        }
        if (malformed) continue;

        // Apply recorded metadata and age filters BEFORE identity recovery.
        if (idGlobRe && !idGlobRe.test(id)) continue;
        if (repoRe && (!sRepo || !repoRe.test(sRepo))) continue;
        if (branchRe && (!sBranch || !branchRe.test(sBranch))) continue;
        if (cwdRe && (!sCwd || !cwdRe.test(sCwd))) continue;
        if (summaryRe && !summaryRe.test(display)) continue;
        if (beforeTs && (!updatedTs || !timestampBefore(updatedTs, beforeTs))) continue;
        if (ageCutoffTs && (!updatedTs || !timestampBefore(updatedTs, ageCutoffTs))) continue;

        var effCwd = sCwd;
        var effRepo = sRepo;
        var effBranch = sBranch;
        if (useImplicitScope) {
            var resolvedId = sessionIdentity.resolveSessionIdentity({
                sessionPath: resolved,
                cwd: sCwd,
                repository: sRepo,
                branch: sBranch,
                scopeRepository: scope.repository,
                scopeBranch: scope.branch
            }, originCache);
            if (resolvedId.unavailable && opts.verbose) {
                process.stderr.write("VERBOSE: Identity recovery unavailable for Copilot session '" + id + "': " + resolvedId.unavailable + '\n');
            }
            if (resolvedId.error) {
                process.stderr.write("Error: Invalid identity recovery evidence for Copilot session '" + id + "' in '" + resolved + "': " + resolvedId.error + '\n');
            }
            effCwd = resolvedId.cwd;
            effRepo = resolvedId.repository;
            effBranch = resolvedId.branch;
            if (!sessionInScope(effCwd, effRepo, effBranch, scope)) continue;
        }

        var eventsPath = path.join(resolved, 'events.jsonl');
        var ecount = 0;
        var esize = 0;
        try {
            var evStat = fs.statSync(eventsPath);
            if (evStat.isFile()) {
                esize = evStat.size;
                if (!opts.skipEventCount) {
                    ecount = countNewlines(eventsPath);
                }
            }
        } catch (_) {
            // No events.jsonl; keep 0/0.
        }

        rows.push({
            idx: rows.length,
            hasUpdated: updatedTs !== null,
            sec: updatedTs ? updatedTs.sec : 0,
            nanos: updatedTs ? updatedTs.nanos : 0,
            id: id,
            display: display,
            cwd: sCwd,
            branch: sBranch,
            repository: sRepo,
            created: sCreated,
            updated: sUpdated,
            eventCount: ecount,
            eventSize: esize,
            path: resolved,
            effRepo: effRepo,
            effBranch: effBranch
        });
    }

    rows.sort(function (a, b) {
        if (a.hasUpdated !== b.hasUpdated) return a.hasUpdated ? -1 : 1;
        if (a.hasUpdated) {
            if (a.sec !== b.sec) return b.sec - a.sec;
            if (a.nanos !== b.nanos) return b.nanos - a.nanos;
        }
        return a.idx - b.idx;
    });

    return rows;
}

function cleanField(v) {
    if (v === undefined || v === null) return '';
    return String(v).replace(/[\x1f\r\n]/g, ' ');
}

if (require.main === module) {
    var args = process.argv.slice(2);
    var opts = {
        stateDir: '',
        all: false,
        onlyId: '',
        idGlob: '',
        repository: '',
        branch: '',
        recordedCwd: '',
        summary: '',
        before: '',
        ageCutoff: null,
        scopeCwd: '',
        scopeRepository: '',
        scopeBranch: '',
        skipEventCount: false,
        withEffective: false,
        verbose: false
    };
    for (var a = 0; a < args.length; a++) {
        var flag = args[a];
        if (flag === '--all') opts.all = true;
        else if (flag === '--skip-event-count') opts.skipEventCount = true;
        else if (flag === '--with-effective-identity') opts.withEffective = true;
        else if (flag === '--verbose') opts.verbose = true;
        else if (flag === '--state-dir') opts.stateDir = args[++a] || '';
        else if (flag === '--id') opts.onlyId = args[++a] || '';
        else if (flag === '--id-glob') opts.idGlob = args[++a] || '';
        else if (flag === '--repository') opts.repository = args[++a] || '';
        else if (flag === '--branch') opts.branch = args[++a] || '';
        else if (flag === '--cwd') opts.recordedCwd = args[++a] || '';
        else if (flag === '--summary') opts.summary = args[++a] || '';
        else if (flag === '--updated-before') opts.before = args[++a] || '';
        else if (flag === '--age-cutoff') {
            var rawCut = args[++a] || '';
            var dot = rawCut.indexOf('.');
            if (dot >= 0) {
                opts.ageCutoff = {
                    sec: parseInt(rawCut.slice(0, dot), 10),
                    nanos: parseInt((rawCut.slice(dot + 1) + '000000000').slice(0, 9), 10)
                };
            }
        }
        else if (flag === '--scope-cwd') opts.scopeCwd = args[++a] || '';
        else if (flag === '--scope-repository') opts.scopeRepository = args[++a] || '';
        else if (flag === '--scope-branch') opts.scopeBranch = args[++a] || '';
    }

    var results = scanSessions(opts);
    var sep = '\x1f';
    var out = '';
    for (var r = 0; r < results.length; r++) {
        var row = results[r];
        var cols = [
            cleanField(row.id),
            cleanField(row.display),
            cleanField(row.cwd),
            cleanField(row.branch),
            cleanField(row.repository),
            cleanField(row.created),
            cleanField(row.updated),
            String(row.eventCount),
            String(row.eventSize),
            cleanField(row.path)
        ];
        if (opts.withEffective) {
            cols.push(cleanField(row.effRepo));
            cols.push(cleanField(row.effBranch));
        }
        out += cols.join(sep) + '\n';
    }
    if (out) process.stdout.write(out);
} else {
    module.exports = {
        parseWorkspaceFields: parseWorkspaceFields,
        parseTimestamp: parseTimestamp,
        scanSessions: scanSessions
    };
}
