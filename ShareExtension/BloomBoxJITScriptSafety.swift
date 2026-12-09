import Foundation
import CryptoKit

/// Compatibility fixes for the known universal protocol, preserving guest-specific handlers.
enum BloomBoxJITScriptSafety {
    static let bridge = #"""
    function send_command(command) {
        if (typeof command !== 'string' || command.length > 16384) throw new Error('Invalid debugger command.');
        const reply = __bloombox_send_command(command);
        if (reply === null || reply === undefined) throw new Error(__bloombox_last_error());
        if ((command.startsWith('vAttach;') || command === 'c') && /^E[0-9a-f]+(?:;|$)/i.test(reply)) {
            const parts = reply.split(';');
            let detail = '';
            if (parts[1] && /^(?:[0-9a-f]{2})+$/i.test(parts[1])) {
                for (let i = 0; i < parts[1].length; i += 2)
                    detail += String.fromCharCode(parseInt(parts[1].slice(i, i + 2), 16));
            }
            throw new Error('Debugger rejected ' + command + ': ' + parts[0] + (detail ? ' — ' + detail : ''));
        }
        if (command === 'c' && /^[WX][0-9a-f]{2}/i.test(reply))
            throw new Error('Guest exited before JIT preparation: ' + reply);
        return reply;
    }
    function prepare_memory_region(address, length) {
        const reply = __bloombox_prepare_memory_region(address, length);
        if (reply === null || reply === undefined) throw new Error(__bloombox_last_error());
        return reply;
    }
    function bloomBoxReadRegister(reply, register, thread) {
        const match = new RegExp('(?:^|;)' + register + ':([0-9a-f]{16});', 'i').exec(reply);
        if (match) return match[1];
        const value = send_command('p' + register + ';thread:' + thread + ';');
        if (!/^[0-9a-f]{16}$/i.test(value))
            throw new Error('Debugger did not return register ' + register + ': ' + value);
        return value;
    }
    """#
    // Contract v1: normalize only the packaged header comment. Any other bundled
    // universal change needs a reviewed digest and regression fixtures.
    static let universalSHA256 = "28df059d3984b744c995e0f14c8d4bb714bf44a0807f1393bb6f2b7660cc2ea3"
    struct ContractError: LocalizedError {
        var errorDescription: String? {
            "The universal JIT script does not match the supported safety contract. Update BloomBox or select a compatible script."
        }
    }

    static func harden(_ source: String, requireUniversal: Bool = false) throws -> String {
        let detach = "const CMD_DETACH = 0;"
        let prepare = "const CMD_PREPARE_REGION = 1;"
        if requireUniversal {
            let body = source.components(separatedBy: "\n").dropFirst().joined(separator: "\n")
            let digest = SHA256.hash(data: Data(body.utf8)).map { String(format: "%02x", $0) }.joined()
            guard digest == universalSHA256 else { throw ContractError() }
        }
        // Legacy/custom scripts have a separate contract. A partially recognized
        // universal script must fail instead of silently losing its patches.
        guard requireUniversal || source.contains("const CMD_DETACH") || source.contains("const CMD_PREPARE_REGION") else { return source }
        guard source.components(separatedBy: detach).count == 2,
              source.components(separatedBy: prepare).count == 2 else { throw ContractError() }
        let originalRegisters = #"""
            let tmpMatch = /T[0-9a-f]+thread:(?<tid>[0-9a-f]+);/.exec(brkResponse);
            tid = tmpMatch ? tmpMatch.groups['tid'] : null;
            tmpMatch = /20:(?<reg>[0-9a-f]{16});/.exec(brkResponse);
            pc = tmpMatch ? tmpMatch.groups['reg'] : null;
            tmpMatch = /10:(?<reg>[0-9a-f]{16});/.exec(brkResponse);
            x16 = tmpMatch ? tmpMatch.groups['reg'] : null;
            if (!tid || !pc || !x16) {
                log(`Failed to extract registers: tid=${tid}, pc=${pc}, x16=${x16}`);
                continue;
            }

        """#
        let originalArguments = #"""
                tmpMatch = /00:(?<reg>[0-9a-f]{16});/.exec(brkResponse);
                x0 = tmpMatch ? tmpMatch.groups['reg'] : null;
                tmpMatch = /01:(?<reg>[0-9a-f]{16});/.exec(brkResponse);
                x1 = tmpMatch ? tmpMatch.groups['reg'] : null;
                if (!x0 || !x1) {
                    log(`Failed to extract registers: x0=${x0}, x1=${x1}`);
                    continue;
                }

        """#
        guard source.components(separatedBy: originalRegisters).count == 2,
              source.components(separatedBy: originalArguments).count == 2 else { throw ContractError() }
        var result = source
        result = result.replacingOccurrences(of: originalRegisters, with: #"""
                let tmpMatch = /thread:((?:p[0-9a-f]+\.)?[0-9a-f]+);/i.exec(brkResponse);
                tid = tmpMatch ? tmpMatch[1] : null;
                if (!tid) {
                    const current = /^QC((?:p[0-9a-f]+\.)?[0-9a-f]+)$/i.exec(send_command('qC'));
                    tid = current ? current[1] : null;
                }
                if (!tid || !/^T[0-9a-f]{2}/i.test(brkResponse))
                    throw new Error('Unexpected debugger stop reply: ' + brkResponse);
                pc = bloomBoxReadRegister(brkResponse, '20', tid);
                x16 = bloomBoxReadRegister(brkResponse, '10', tid);

            """#)
        result = result.replacingOccurrences(of: originalArguments, with: "        x0 = bloomBoxReadRegister(brkResponse, '00', tid);\n        x1 = bloomBoxReadRegister(brkResponse, '01', tid);\n")
        return result
    }
}
