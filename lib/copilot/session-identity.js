#!/usr/bin/env node
'use strict';

// Streaming read-only Copilot session identity recovery (Node v12 compatible).
// Ported from Shmuelie.Copilot SessionIdentity.ps1 and SessionIdentityJournal.cs.
var fs = require('fs');
var path = require('path');
var childProcess = require('child_process');
var repoIdentity = require('./repository-identity.js');

var BUFFER_SIZE = 65536;
var CLEAN_GIT_UNSET = [
    'GIT_DIR', 'GIT_WORK_TREE', 'GIT_COMMON_DIR', 'GIT_INDEX_FILE',
    'GIT_OBJECT_DIRECTORY', 'GIT_ALTERNATE_OBJECT_DIRECTORIES',
    'GIT_NAMESPACE', 'GIT_CEILING_DIRECTORIES', 'GIT_DISCOVERY_ACROSS_FILESYSTEM'
];

function cleanGitEnv() {
    var env = {};
    var keys = Object.keys(process.env);
    for (var i = 0; i < keys.length; i++) {
        var k = keys[i];
        if (CLEAN_GIT_UNSET.indexOf(k) === -1) env[k] = process.env[k];
    }
    env.GIT_OPTIONAL_LOCKS = '0';
    env.GIT_NO_LAZY_FETCH = '1';
    return env;
}

function isPlainObject(v) {
    return v !== null && typeof v === 'object' && !Array.isArray(v);
}

function isRepositoryCompatible(recorded, canonical) {
    if (!recorded) return true;
    if (recorded.toLowerCase() === canonical.toLowerCase()) return true;
    var parts = canonical.split('/');
    if (parts.length !== 3) return false;
    var recLower = recorded.toLowerCase();
    var shortShape = (parts[1] + '/' + parts[2]).toLowerCase();
    return recLower === shortShape || recLower === ('defaultcollection/' + shortShape);
}

function decodeJsonStringToken(text) {
    if (text.indexOf('\\') < 0) return text;
    var out = '';
    for (var i = 0; i < text.length; i++) {
        var c = text.charAt(i);
        if (c !== '\\') {
            out += c;
            continue;
        }
        if (++i >= text.length) throw new Error('Invalid JSON string escape.');
        var esc = text.charAt(i);
        if (esc === '"') out += '"';
        else if (esc === '\\') out += '\\';
        else if (esc === '/') out += '/';
        else if (esc === 'b') out += '\b';
        else if (esc === 'f') out += '\f';
        else if (esc === 'n') out += '\n';
        else if (esc === 'r') out += '\r';
        else if (esc === 't') out += '\t';
        else if (esc === 'u') {
            if (i + 4 >= text.length) throw new Error('Invalid JSON Unicode escape.');
            var hex = text.slice(i + 1, i + 5);
            if (!/^[0-9a-fA-F]{4}$/.test(hex)) throw new Error('Invalid JSON Unicode escape.');
            out += String.fromCharCode(parseInt(hex, 16));
            i += 4;
        } else {
            throw new Error('Invalid JSON string escape.');
        }
    }
    return out;
}

function decodeUtf16Slice(buf, bigEndian) {
    if (!bigEndian) return buf.toString('utf16le');
    var swapped = Buffer.allocUnsafe(buf.length);
    for (var i = 0; i + 1 < buf.length; i += 2) {
        swapped[i] = buf[i + 1];
        swapped[i + 1] = buf[i];
    }
    return swapped.toString('utf16le');
}

function readSnapshotSlice(fd, snapshotLen, buffer, bufFileOffset, bufLen, lineStart, lineEnd, encoding) {
    var byteCount = lineEnd - lineStart;
    if (byteCount <= 0) return '';
    if (lineStart >= bufFileOffset && (lineStart - bufFileOffset) + byteCount <= bufLen) {
        var off = lineStart - bufFileOffset;
        var view = buffer.slice(off, off + byteCount);
        if (encoding === 'utf8') return view.toString('utf8');
        return decodeUtf16Slice(view, encoding === 'utf16be');
    }
    var slice = Buffer.allocUnsafe(byteCount);
    var total = 0;
    while (total < byteCount) {
        var remaining = Math.min(byteCount - total, Math.max(0, snapshotLen - (lineStart + total)));
        if (remaining <= 0) {
            var e1 = new Error('The identity recovery journal changed while being read.');
            e1.unavailable = true;
            throw e1;
        }
        var n = fs.readSync(fd, slice, total, remaining, lineStart + total);
        if (n === 0) {
            var e2 = new Error('The identity recovery journal changed while being read.');
            e2.unavailable = true;
            throw e2;
        }
        total += n;
    }
    if (encoding === 'utf8') return slice.toString('utf8');
    return decodeUtf16Slice(slice, encoding === 'utf16be');
}

function isLifecycleType(t) {
    return t === 'session.start' || t === 'session.resume' || t === 'session.context_changed';
}

function scanUtf8Records(fd, snapshotLen, startOffset, onRecord) {
    var buffer = Buffer.allocUnsafe(BUFFER_SIZE);
    var bufPos = 0, bufLen = 0, bufFileOffset = startOffset, position = startOffset;
    var token = Buffer.allocUnsafe(512);

    while (true) {
        var lineStart = position;
        var depth = 0;
        var quoted = false, escaped = false, expectType = false, foundType = false;
        var pending = null, type = null;
        var tokenLen = 0, tokenOverflow = false, eof = false;

        while (true) {
            if (bufPos >= bufLen) {
                bufFileOffset = position;
                var toRead = Math.min(BUFFER_SIZE, Math.max(0, snapshotLen - position));
                bufLen = toRead > 0 ? fs.readSync(fd, buffer, 0, toRead, position) : 0;
                bufPos = 0;
                if (bufLen === 0) {
                    eof = true;
                    break;
                }
            }
            var b = buffer[bufPos++];
            position++;
            if (b === 0x0A || b === 0x0D) break;

            if (quoted) {
                if (!escaped && b === 0x22) {
                    quoted = false;
                    if (depth === 1) {
                        pending = tokenOverflow ? null : token.toString('utf8', 0, tokenLen);
                    }
                } else {
                    if (depth === 1 && !tokenOverflow) {
                        if (tokenLen < token.length) token[tokenLen++] = b;
                        else tokenOverflow = true;
                    }
                    if (escaped) escaped = false;
                    else if (b === 0x5C) escaped = true;
                }
                continue;
            }

            if (b === 0x20 || b === 0x09) continue;

            if (pending !== null) {
                if (b === 0x3A) {
                    expectType = !foundType && decodeJsonStringToken(pending) === 'type';
                } else if (expectType && !foundType) {
                    type = decodeJsonStringToken(pending);
                    foundType = true;
                    expectType = false;
                }
                pending = null;
            }

            if (b === 0x22) {
                quoted = true;
                escaped = false;
                tokenLen = 0;
                tokenOverflow = false;
            } else if (b === 0x7B || b === 0x5B) {
                if (expectType && depth === 1) throw new Error('Event type must be a string.');
                depth++;
            } else if (b === 0x7D || b === 0x5D) {
                depth--;
            }
        }

        var lineEnd = eof ? position : position - 1;
        if (eof && lineStart === lineEnd) return null;

        if (pending !== null && expectType && !foundType) {
            type = decodeJsonStringToken(pending);
        }

        if (eof && (quoted || depth > 0)) {
            return 'Identity recovery journal has an incomplete trailing record.';
        }

        if (isLifecycleType(type)) {
            var json = readSnapshotSlice(fd, snapshotLen, buffer, bufFileOffset, bufLen, lineStart, lineEnd, 'utf8');
            onRecord(json);
        }

        if (eof) return null;
    }
}

function scanUtf16Records(fd, snapshotLen, bigEndian, onRecord) {
    var buffer = Buffer.allocUnsafe(BUFFER_SIZE);
    var bufPos = 0, bufLen = 0, bufFileOffset = 2, position = 2;
    var encoding = bigEndian ? 'utf16be' : 'utf16le';

    while (true) {
        var lineStart = position;
        var depth = 0;
        var quoted = false, escaped = false, expectType = false, foundType = false;
        var pending = null, type = null;
        var tokenChars = '', tokenOverflow = false, eof = false;

        while (true) {
            if (bufPos + 1 >= bufLen) {
                var leftover = bufLen - bufPos;
                if (leftover === 1) buffer[0] = buffer[bufPos];
                bufFileOffset = position - leftover;
                var readPos = position;
                var maxRead = Math.min(BUFFER_SIZE - leftover, Math.max(0, snapshotLen - readPos));
                var readCount = maxRead > 0 ? fs.readSync(fd, buffer, leftover, maxRead, readPos) : 0;
                bufLen = leftover + readCount;
                bufPos = 0;
                if (bufLen < 2) {
                    eof = true;
                    break;
                }
            }
            var code = bigEndian
                ? ((buffer[bufPos] << 8) | buffer[bufPos + 1])
                : (buffer[bufPos] | (buffer[bufPos + 1] << 8));
            bufPos += 2;
            position += 2;
            var ch = String.fromCharCode(code);
            if (ch === '\n' || ch === '\r') break;

            if (quoted) {
                if (!escaped && ch === '"') {
                    quoted = false;
                    if (depth === 1) pending = tokenOverflow ? null : tokenChars;
                } else {
                    if (depth === 1 && !tokenOverflow) {
                        if (tokenChars.length < 256) tokenChars += ch;
                        else tokenOverflow = true;
                    }
                    if (escaped) escaped = false;
                    else if (ch === '\\') escaped = true;
                }
                continue;
            }

            if (/\s/.test(ch)) continue;

            if (pending !== null) {
                if (ch === ':') {
                    expectType = !foundType && decodeJsonStringToken(pending) === 'type';
                } else if (expectType && !foundType) {
                    type = decodeJsonStringToken(pending);
                    foundType = true;
                    expectType = false;
                }
                pending = null;
            }

            if (ch === '"') {
                quoted = true;
                escaped = false;
                tokenChars = '';
                tokenOverflow = false;
            } else if (ch === '{' || ch === '[') {
                if (expectType && depth === 1) throw new Error('Event type must be a string.');
                depth++;
            } else if (ch === '}' || ch === ']') {
                depth--;
            }
        }

        var lineEnd = eof ? position : position - 2;
        if (eof && lineStart === lineEnd) return null;

        if (pending !== null && expectType && !foundType) {
            type = decodeJsonStringToken(pending);
        }

        if (eof && (quoted || depth > 0)) {
            return 'Identity recovery journal has an incomplete trailing record.';
        }

        if (isLifecycleType(type)) {
            var json = readSnapshotSlice(fd, snapshotLen, buffer, bufFileOffset, bufLen, lineStart, lineEnd, encoding);
            onRecord(json);
        }

        if (eof) return null;
    }
}

function readLifecycleContext(sessionPath) {
    var journal = path.join(sessionPath, 'events.jsonl');
    var statBefore;
    try {
        statBefore = fs.statSync(journal);
    } catch (err) {
        if (err && err.code === 'ENOENT') return { context: null, unavailable: null };
        throw err;
    }
    if (!statBefore.isFile()) return { context: null, unavailable: null };

    var sessionId = path.basename(sessionPath);
    var snapshotLen = statBefore.size;
    var latest = null;
    var unavailable = null;

    var fd = fs.openSync(journal, 'r');
    try {
        var bom = Buffer.alloc(3);
        var bomRead = snapshotLen > 0 ? fs.readSync(fd, bom, 0, Math.min(3, snapshotLen), 0) : 0;

        var onRecord = function (jsonText) {
            var ev = JSON.parse(jsonText);
            if (!isPlainObject(ev) || !isPlainObject(ev.data)) {
                throw new Error('Lifecycle data must be an object.');
            }
            if (ev.data.sessionId && ev.data.sessionId !== sessionId) {
                throw new Error('Lifecycle sessionId does not match the session directory.');
            }
            // A later lifecycle boundary without context invalidates older evidence.
            latest = ev.data.context !== undefined ? ev.data.context : null;
            if (latest !== null && !isPlainObject(latest)) {
                throw new Error('Lifecycle context must be an object.');
            }
        };

        if (bomRead >= 2 && bom[0] === 0xFF && bom[1] === 0xFE) {
            unavailable = scanUtf16Records(fd, snapshotLen, false, onRecord);
        } else if (bomRead >= 2 && bom[0] === 0xFE && bom[1] === 0xFF) {
            unavailable = scanUtf16Records(fd, snapshotLen, true, onRecord);
        } else {
            var startOffset = (bomRead === 3 && bom[0] === 0xEF && bom[1] === 0xBB && bom[2] === 0xBF) ? 3 : 0;
            unavailable = scanUtf8Records(fd, snapshotLen, startOffset, onRecord);
        }
    } finally {
        fs.closeSync(fd);
    }

    if (unavailable) return { context: null, unavailable: unavailable };

    var statAfter;
    try {
        statAfter = fs.statSync(journal);
    } catch (_) {
        return { context: null, unavailable: 'Identity recovery journal changed while being read.' };
    }
    if (statAfter.size !== statBefore.size || statAfter.mtimeMs !== statBefore.mtimeMs) {
        return { context: null, unavailable: 'Identity recovery journal changed while being read.' };
    }

    if (latest) {
        var fields = ['repository', 'branch', 'cwd', 'gitRoot', 'hostType', 'repositoryHost'];
        for (var i = 0; i < fields.length; i++) {
            var f = fields[i];
            if (latest[f] !== undefined && latest[f] !== null && typeof latest[f] !== 'string') {
                throw new Error('Lifecycle context ' + f + ' must be a string.');
            }
        }
    }
    return { context: latest, unavailable: null };
}

function getRecordedOriginIdentity(targetPath, originCache) {
    if (!targetPath || !path.isAbsolute(targetPath)) return null;
    var cacheKey = path.resolve(targetPath);
    if (originCache && Object.prototype.hasOwnProperty.call(originCache, cacheKey)) {
        var cached = originCache[cacheKey];
        if (cached.error) throw cached.error;
        return cached.value;
    }

    var compute = function () {
        var st;
        try {
            st = fs.statSync(cacheKey);
        } catch (_) {
            return null;
        }
        if (!st.isDirectory()) return null;

        var env = cleanGitEnv();
        var inside = childProcess.spawnSync('git', ['-C', cacheKey, 'rev-parse', '--is-inside-work-tree'], {
            encoding: 'utf8',
            env: env,
            stdio: ['ignore', 'pipe', 'ignore']
        });
        if (inside.status !== 0 || !inside.stdout) return null;
        var insideLines = inside.stdout.replace(/\r\n/g, '\n').replace(/\n$/, '').split('\n');
        if (insideLines.length !== 1 || insideLines[0] !== 'true') return null;

        var originRes = childProcess.spawnSync('git', ['-C', cacheKey, 'config', '--get-all', 'remote.origin.url'], {
            encoding: 'utf8',
            env: env,
            stdio: ['ignore', 'pipe', 'ignore']
        });
        var urls = (originRes.stdout || '').replace(/\r\n/g, '\n').split('\n').filter(function (s) { return s.length > 0; });
        if (originRes.status !== 0 || urls.length !== 1) {
            throw new Error('Recorded Git path does not have one origin.');
        }
        var identity = repoIdentity.parseAdoOrigin(urls[0]) || repoIdentity.parseGitHubOrigin(urls[0]);
        if (!identity) {
            throw new Error('Recorded Git origin is not recognized.');
        }
        return identity;
    };

    if (!originCache) return compute();
    try {
        var value = compute();
        originCache[cacheKey] = { value: value, error: null };
        return value;
    } catch (err) {
        originCache[cacheKey] = { value: null, error: err };
        throw err;
    }
}

function resolveSessionIdentity(input, originCache) {
    var sessionPath = input.sessionPath || '';
    var cwd = input.cwd || '';
    var repository = input.repository || '';
    var branch = input.branch || '';
    var scopeRepo = input.scopeRepository || '';
    var scopeBranch = input.scopeBranch || '';

    var recorded = {
        cwd: cwd,
        repository: repository,
        branch: branch,
        unavailable: null,
        error: null
    };
    if (!scopeRepo || !scopeBranch) return recorded;

    var adoScope = scopeRepo.split('/').length === 3;
    if ((branch && branch !== scopeBranch) ||
        (repository && !isRepositoryCompatible(repository, scopeRepo))) {
        return recorded;
    }

    var legacy = adoScope && Boolean(repository) &&
        (repository.split('/').length === 2 || /^DefaultCollection\//i.test(repository));
    if (repository && branch && !legacy) return recorded;

    try {
        var lifecycle = readLifecycleContext(sessionPath);
        if (lifecycle.unavailable) {
            recorded.unavailable = lifecycle.unavailable;
            return recorded;
        }
        var context = lifecycle.context;
        var effectiveRepo = repository;
        var effectiveBranch = branch;
        var effectiveCwd = cwd;
        var paths = [];
        if (cwd) paths.push(cwd);

        if (context) {
            var contextPaths = [];
            if (context.cwd) contextPaths.push(context.cwd);
            if (context.gitRoot) contextPaths.push(context.gitRoot);
            if ((cwd && contextPaths.length > 0 && contextPaths.indexOf(cwd) === -1) ||
                (branch && context.branch && context.branch !== branch)) {
                return recorded;
            }

            var contextRepo = context.repository || '';
            var organization = null;
            var hostTypeLower = context.hostType ? context.hostType.toLowerCase() : '';
            var repoHostLower = context.repositoryHost ? context.repositoryHost.toLowerCase() : '';

            if (context.repositoryHost) {
                var vsMatch = /^([a-z0-9](?:[a-z0-9-]*[a-z0-9])?)\.visualstudio\.com$/i.exec(context.repositoryHost);
                if (vsMatch) {
                    organization = vsMatch[1].toLowerCase();
                } else if (repoHostLower !== 'dev.azure.com' &&
                           repoHostLower !== 'ssh.dev.azure.com' &&
                           repoHostLower !== 'github.com') {
                    throw new Error('Lifecycle repositoryHost is not a supported ADO hostname.');
                }
                if ((repoHostLower === 'github.com' && adoScope) ||
                    (repoHostLower !== 'github.com' && hostTypeLower &&
                     hostTypeLower !== 'ado' && hostTypeLower !== 'azure-devops' && hostTypeLower !== 'azuredevops')) {
                    return recorded;
                }
            }
            if (hostTypeLower &&
                hostTypeLower !== 'ado' && hostTypeLower !== 'azure-devops' &&
                hostTypeLower !== 'azuredevops' && hostTypeLower !== 'github') {
                return recorded;
            }
            if (hostTypeLower === 'github' && adoScope) return recorded;

            if (organization) {
                if (contextRepo) {
                    var cParts = contextRepo.split('/');
                    if (cParts.length === 2) {
                        contextRepo = organization + '/' + contextRepo;
                    } else if (cParts.length === 3 && cParts[0].toLowerCase() === 'defaultcollection') {
                        contextRepo = organization + '/' + cParts[1] + '/' + cParts[2];
                    } else if (cParts.length !== 3 || cParts[0].toLowerCase() !== organization) {
                        return recorded;
                    }
                } else if (legacy) {
                    var rParts = repository.split('/');
                    contextRepo = organization + '/' + rParts[rParts.length - 2] + '/' + rParts[rParts.length - 1];
                }
            }

            if (contextRepo) {
                var parts = contextRepo.split('/');
                var canonical = null;
                if (parts.length === 3 && parts[0].toLowerCase() !== 'defaultcollection') {
                    var url = 'https://dev.azure.com/' + encodeURIComponent(parts[0]) + '/' +
                        encodeURIComponent(parts[1]) + '/_git/' + encodeURIComponent(parts[2]);
                    canonical = repoIdentity.parseAdoOrigin(url);
                } else if (!adoScope && parts.length === 2) {
                    canonical = repoIdentity.parseGitHubOrigin('https://github.com/' + contextRepo);
                }
                if (canonical) {
                    if (!isRepositoryCompatible(repository, canonical)) return recorded;
                    effectiveRepo = canonical;
                } else if (adoScope && (parts.length === 2 ||
                    (parts.length === 3 && parts[0].toLowerCase() === 'defaultcollection'))) {
                    if (repository && repository.toLowerCase() !== contextRepo.toLowerCase() &&
                        !isRepositoryCompatible(contextRepo, repository)) {
                        return recorded;
                    }
                    if (!repository) effectiveRepo = contextRepo;
                } else {
                    return recorded;
                }
            }

            if (!branch && context.branch) effectiveBranch = context.branch;
            if (!cwd && context.cwd) effectiveCwd = context.cwd;
            if (context.cwd && paths.indexOf(context.cwd) === -1) paths.push(context.cwd);
            if (context.gitRoot && paths.indexOf(context.gitRoot) === -1) paths.push(context.gitRoot);
        }

        var stillLegacy = adoScope && Boolean(effectiveRepo) &&
            (effectiveRepo.split('/').length === 2 || /^DefaultCollection\//i.test(effectiveRepo));
        if (!effectiveRepo || stillLegacy) {
            var seenLower = {};
            var origins = [];
            for (var p = 0; p < paths.length; p++) {
                var resolved = getRecordedOriginIdentity(paths[p], originCache);
                if (resolved) {
                    var key = resolved.toLowerCase();
                    if (!seenLower[key]) {
                        seenLower[key] = true;
                        origins.push(resolved);
                    }
                }
            }
            if (origins.length > 1) return recorded;
            if (origins.length === 1) {
                if (!isRepositoryCompatible(effectiveRepo, origins[0])) return recorded;
                effectiveRepo = origins[0];
            }
        }

        return {
            cwd: effectiveCwd,
            repository: effectiveRepo,
            branch: effectiveBranch,
            unavailable: null,
            error: null
        };
    } catch (err) {
        if (err && err.unavailable) {
            recorded.unavailable = err.message;
            return recorded;
        }
        recorded.error = err && err.message ? err.message : String(err);
        return recorded;
    }
}

function sanitizeField(v) {
    if (!v) return '';
    return String(v).replace(/[\x1f\r\n]/g, ' ');
}

if (require.main === module) {
    if (process.argv[2] === '--args') {
        var out = resolveSessionIdentity({
            sessionPath: process.argv[3] || '',
            cwd: process.argv[4] || '',
            repository: process.argv[5] || '',
            branch: process.argv[6] || '',
            scopeRepository: process.argv[7] || '',
            scopeBranch: process.argv[8] || ''
        }, null);
        var fsSep = '\x1f';
        process.stdout.write(
            [
                sanitizeField(out.cwd),
                sanitizeField(out.repository),
                sanitizeField(out.branch),
                sanitizeField(out.unavailable),
                sanitizeField(out.error)
            ].join(fsSep) + '\n'
        );
    } else {
        var raw = fs.readFileSync(0, 'utf8');
        var payload = JSON.parse(raw);
        if (Array.isArray(payload)) {
            var cache = {};
            var results = payload.map(function (item) {
                return resolveSessionIdentity(item, cache);
            });
            process.stdout.write(JSON.stringify(results) + '\n');
        } else {
            process.stdout.write(JSON.stringify(resolveSessionIdentity(payload, null)) + '\n');
        }
    }
} else {
    module.exports = {
        isRepositoryCompatible: isRepositoryCompatible,
        readLifecycleContext: readLifecycleContext,
        getRecordedOriginIdentity: getRecordedOriginIdentity,
        resolveSessionIdentity: resolveSessionIdentity
    };
}
