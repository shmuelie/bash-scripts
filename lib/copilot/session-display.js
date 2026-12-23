#!/usr/bin/env node
'use strict';

var fs = require('fs');
var argv = (typeof process !== 'undefined' && Array.isArray(process.argv)) ? process.argv.slice(2) : [];
var previewDir = null;
for (var argIndex = 0; argIndex < argv.length; argIndex++) {
    if (argv[argIndex] === '--preview-dir' && argIndex + 1 < argv.length) {
        previewDir = argv[argIndex + 1];
        argIndex++;
    }
}
var sessions = JSON.parse(fs.readFileSync(0, 'utf8'));
function sanitize(value) {
    return String(value == null ? '' : value).replace(/[\p{Cc}\p{Zl}\p{Zp}]/gu, ' ');
}
function textElements(text) {
    if (typeof Intl.Segmenter === 'function') {
        return Array.from(new Intl.Segmenter(undefined, { granularity: 'grapheme' }).segment(text),
            function (part) { return part.segment; });
    }
    // Node 12 has Unicode properties but not Intl.Segmenter. Retain combining
    // marks, emoji modifiers, flags, and joined emoji as whole display elements.
    var result = [];
    Array.from(text).forEach(function (character) {
        var previous = result.length ? result[result.length - 1] : '';
        var extend = /[\p{Grapheme_Extend}\p{Mc}\p{Emoji_Modifier}\u200d]/u.test(character);
        var joined = previous.endsWith('\u200d') && /\p{Extended_Pictographic}/u.test(previous) &&
            /\p{Extended_Pictographic}/u.test(character);
        var flag = /^\p{Regional_Indicator}$/u.test(previous) && /^\p{Regional_Indicator}$/u.test(character);
        if (previous && (extend || joined || flag)) result[result.length - 1] += character;
        else result.push(character);
    });
    return result;
}
function isWideCodePoint(code) {
    return code >= 0x1100 && (
        code <= 0x115F ||
        code === 0x2329 || code === 0x232A ||
        (code >= 0x2E80 && code <= 0x303E) ||
        (code >= 0x3040 && code <= 0xA4CF) ||
        (code >= 0xAC00 && code <= 0xD7A3) ||
        (code >= 0xF900 && code <= 0xFAFF) ||
        (code >= 0xFE10 && code <= 0xFE19) ||
        (code >= 0xFE30 && code <= 0xFE6F) ||
        (code >= 0xFF00 && code <= 0xFF60) ||
        (code >= 0xFFE0 && code <= 0xFFE6) ||
        (code >= 0x20000 && code <= 0x3FFFD)
    );
}
function displayWidth(text) {
    var total = 0;
    textElements(text).forEach(function (cluster) {
        if (!cluster || /^[\p{Mn}\p{Me}\p{Cf}\u200d\ufe0e\ufe0f]+$/u.test(cluster)) return;
        if (/\p{Extended_Pictographic}/u.test(cluster) || /^\p{Regional_Indicator}{2}$/u.test(cluster)) {
            total += 2;
            return;
        }
        var code = cluster.codePointAt(0);
        total += isWideCodePoint(code) ? 2 : 1;
    });
    return total;
}
var displays = sessions.map(function (session) {
    var name = sanitize(session.name);
    var elements = textElements(name);
    return {
        name: name,
        label: elements.length > 80 ? elements.slice(0, 77).join('') + '...' : name,
        branch: sanitize(session.branch)
    };
});
var counts = Object.create(null);
displays.forEach(function (display) { counts[display.label] = (counts[display.label] || 0) + 1; });
var pathModule = previewDir ? require('path') : null;
var output = sessions.map(function (session, index) {
    var display = displays[index];
    var label = display.label + (counts[display.label] > 1 && display.branch.trim() ? ' (' + display.branch + ')' : '');
    var help = 'Id: ' + sanitize(session.id) + '\nName: ' + display.name +
        '\nRepository: ' + sanitize(session.repository) + '\nBranch: ' + display.branch +
        '\nCwd: ' + sanitize(session.cwd) + '\nUpdated: ' + sanitize(session.updatedAt || '(unknown)') +
        '\nEvents: ' + sanitize(session.eventCount);
    if (previewDir) {
        fs.writeFileSync(pathModule.join(previewDir, String(index)), help + '\n', 'utf8');
    }
    return {
        label: label,
        width: displayWidth(label),
        help: help
    };
});
process.stdout.write(JSON.stringify(output));
