// wsl.exe de mentira para probar la ventana del instalador en GitHub Actions
// (Windows sin Ubuntu). Contesta como contestaría gymtrack.sh. No es parte del instalador.
using System;
using System.IO;
using System.Linq;

public static class FakeWsl {
    static void Say(string s) { Console.Out.Write(s + "\n"); }

    public static int Main(string[] args) {
        string all = string.Join(" ", args);
        // Dos a la vez (la revisión silenciosa y un botón) pueden querer anotar en el mismo momento.
        for (int n = 0; ; n++) {
            try { File.AppendAllText(Path.Combine(Path.GetTempPath(), "fake-wsl.log"), all + Environment.NewLine); break; }
            catch (IOException) { if (n >= 50) throw; System.Threading.Thread.Sleep(20); }
        }

        if (args.Contains("-l")) { Say("Ubuntu"); return 0; }
        if (args.Contains("--install")) { return 0; }
        if (args.Contains("--status") || args.Contains("--import") || args.Contains("--unregister")) { Say("(prueba) " + all); return 0; }
        if (all.Contains("cat >")) { Console.In.ReadToEnd(); return 0; }
        if (all.Contains("ip route")) { Say("172.20.0.1"); return 0; }
        // Red NAT normal: esta prueba no imprime NADA (es lo que rompía "Preparar todo").
        if (all.Contains("/dev/tcp/127.0.0.1")) { return 0; }
        // El puente: la primera vez no contesta (como al prender la PC); después de armarlo, sí.
        if (all.Contains("/dev/tcp/172.20.0.1")) {
            string up = Path.Combine(Path.GetTempPath(), "fake-wsl-puente");
            if (File.Exists(up)) Say("si"); else File.WriteAllText(up, "");
            return 0;
        }

        int i = Array.FindIndex(args, a => a.EndsWith("gymtrack.sh"));
        if (i < 0) { return 0; }
        string action = i + 1 < args.Length ? args[i + 1] : "check";
        switch (action) {
            case "colgado":                       // WSL que no contesta
                System.Threading.Thread.Sleep(60000); return 0;
            case "cancelar":
                Say("CANCELADO"); return 0;
            case "check":
                Say("CHECK|swift|ok|6.4.4"); Say("CHECK|xtool|ok|"); Say("CHECK|sdk|ok|"); Say("CHECK|usb|ok|");
                Say("CHECK|repo|ok|/home/tiago/gymtracksantiago"); Say("CHECK|relay|falta|172.20.0.1"); Say("CHECK|user|ok|tiago");
                return 0;
            case "devices":
                Say("DEVICE|00008120-000A1B2C3D4E5F|iPhone de Santiago|iPhone15,4|18.2|USB");
                Say("DEVICE|00008101-001122334455AA|iPhone viejo|iPhone13,2|17.6|WiFi");
                return 0;
            case "install":
                Say("Servicio de Apple: 172.20.0.1:27015");
                Say("Bajando lo último de GitHub en /home/tiago/gymtracksantiago ...");
                if (args.Contains("web")) {
                    // No compila: no debe decir "no se pudo hablar con el iPhone".
                    Say("/home/tiago/gymtracksantiago/ios/Sources/GymTrack/WebAppView.swift:12:5: error: cannot find 'foo' in scope");
                    Say("/home/tiago/gymtracksantiago/ios/Sources/GymTrack/Health.swift:40:9: error: missing return");
                    Say("");
                    Say("STAGE|compilar");
                    Say("BUILDERR|/home/tiago/gymtracksantiago/ios/Sources/GymTrack/WebAppView.swift:12:5: error: cannot find 'foo' in scope");
                    Say("BUILDERR|/home/tiago/gymtracksantiago/ios/Sources/GymTrack/Health.swift:40:9: error: missing return");
                    Say("ERRORLINE|/home/tiago/gymtracksantiago/ios/Sources/GymTrack/Health.swift:40:9: error: missing return");
                    Say("AUTH|si");
                    Say("ERROR: La instalación falló (mirá el detalle arriba). La app que ya estaba en el iPhone no se tocó.");
                    return 1;
                }
                Say("Installing to device: iPhone de Santiago (udid: 00008120-000A1B2C3D4E5F)");
                Say("Compilando e instalando GymTrack nativa (la primera vez tarda varios minutos)...");
                Say("[401/520] Compiling GymTrackNative SessionStore.swift");
                Console.Out.Write("[Connecting]   0%\r[Connecting] 100%\n");
                if (all.Contains("network")) {
                    // Falla que NO es de la cuenta de Apple: no debe decir "sesión vencida".
                    Say("");
                    Say("Build complete! (38.75 secs)");
                    Say("Waiting for device to be connected...");
                    Say("Error: Operation not permitted");
                    Say("STAGE|enviar");
                    Say("ERRORLINE|Error: Operation not permitted");
                    Say("AUTH|si");
                    Say("ERROR: La instalación falló (mirá el detalle arriba). La app que ya estaba en el iPhone no se tocó.");
                    return 1;
                }
                Console.Out.Write("[Verifying]  50%\r[Verifying] 100%\n");
                Say("COMMIT|0123456789abcdef0123456789abcdef01234567");
                Say("LISTO: GymTrack nativa quedó instalado.");
                // Como en la PC de Santiago: instala bien pero bash sale con 127.
                Say(".gymtrack-instalador/gymtrack.sh: line 331: $'\\r': command not found");
                return 127;
            case "ipa":
                Say("LISTO: copié GymTrackNative.ipa a C:\\Users\\prueba\\Desktop");
                return 0;
            case "changed":
                Say("REMOTE|0123456789abcdef0123456789abcdef01234567"); Say("CHANGED|si");
                return 0;
            case "authstatus":
                Say("AUTH|si"); return 0;
            case "relogin":
                Console.In.ReadToEnd(); Say("RELOGIN|ok"); return 0;
            // Modo "app lista": GitHub arma la app y acá solo se firma e instala.
            case "lcheck":
                Say("CHECK|xtool|ok|"); Say("CHECK|auth|falta|"); Say("CHECK|relay|ok|172.20.0.1"); Say("CHECK|user|ok|root");
                return 0;
            case "lsetup":
                Say("== Bajando xtool (firma e instala la app; no hace falta Xcode) =="); Say("xtool listo."); Say("LISTO");
                return 0;
            case "login": {
                string pw = Console.In.ReadLine();
                if (pw != "clave-de-prueba") { Say("ERROR: la contraseña llegó distinta: " + pw.Length + " caracteres."); return 1; }
                Say("Iniciando sesión en Apple con " + args[i + 2] + "...");
                Console.Out.Write("Code: "); Console.Out.Flush();
                string code = Console.In.ReadLine();
                if (code != "123456") { Say("Error: código incorrecto"); Say("AUTH|no"); return 1; }
                Say("Logged in."); Say("AUTH|si"); Say("LOGIN|ok");
                return 0;
            }
            case "ldevices":
                Say("DEVICE|00008120-000A1B2C3D4E5F|iPhone de Santiago|||USB");
                Say("DEVICE|00008101-001122334455AA|iPhone de Sofi|||WiFi");
                return 0;
            case "llatest":
                if (args.Contains("privada")) { Say("LATEST|7777777777777777777777777777777777777777|2026-12-31T06:00:00Z"); return 0; }
                Say("LATEST|89abcdef0123456789abcdef0123456789abcdef|2026-12-31T06:00:00Z");
                return 0;
            // La otra app (privada): GitHub da un código y después se busca sola.
            case "plogin":
                Say("Entrando a GitHub...");
                Say("! First copy your one-time code: AB12-CD34");
                Say("Open this URL to continue in your web browser: https://github.com/login/device");
                System.Threading.Thread.Sleep(1500);
                Say("Buscando tu app privada..."); Say("PRIVADA|App de prueba"); Say("LISTO: encontré App de prueba.");
                return 0;
            case "plogout":
                Say("LISTO: cerré la sesión de GitHub en esta PC."); return 0;
            case "linstall":
                Say("Servicio de Apple: 172.20.0.1:27015");
                if (args.Contains("privada")) {
                    Say("Bajando App de prueba ya armada (versión 7777777)...");
                    Say("Installing to device: iPhone de Santiago (udid: 00008120-000A1B2C3D4E5F)");
                    Console.Out.Write("[Verifying]  50%\r[Verifying] 100%\n");
                    Say("Successfully installed!"); Say("APP|privada");
                    Say("COMMIT|7777777777777777777777777777777777777777");
                    Say("LISTO: App de prueba quedó instalado.");
                    return 0;
                }
                Say("Bajando GymTrack nativa ya armada...");
                string lento = Path.Combine(Path.GetTempPath(), "fake-wsl-lento");
                for (int pc = 0; pc <= 100; pc += 20) {
                    Console.Error.Write("\r" + new string('#', pc / 2).PadRight(50) + " " + pc.ToString().PadLeft(3) + ".0%"); Console.Error.Flush();
                    if (pc == 40 && File.Exists(lento)) { File.Delete(lento); System.Threading.Thread.Sleep(60000); }   // para probar Cancelar
                }
                Console.Error.Write("\n");
                Say("Firmando con tu Apple ID e instalando GymTrack nativa...");
                Say("Waiting for device to be connected...");
                if (all.Contains("network")) {
                    Say("Error: Operation not permitted");
                    Say("STAGE|enviar"); Say("ERRORLINE|Error: Operation not permitted"); Say("AUTH|si");
                    Say("ERROR: La instalación falló (mirá el detalle arriba). La app que ya estaba en el iPhone no se tocó.");
                    return 1;
                }
                Say("Installing to device: iPhone de Santiago (udid: 00008120-000A1B2C3D4E5F)");
                // La primera vez en esta PC, Apple pide cambiar el certificado de la otra PC.
                string mark = Path.Combine(Path.GetTempPath(), "fake-wsl-certificado-aca");
                if (!File.Exists(mark)) {
                    Say("The following certificates must be revoked:");
                    Say("- Apple Development: otra PC (expires 6 Jan 2027)");
                    Console.Out.Write("Continue? (yes/no): "); Console.Out.Flush();
                    string ans = Console.In.ReadLine();
                    File.AppendAllText(Path.Combine(Path.GetTempPath(), "fake-wsl.log"), "linstall leyó: [" + (ans ?? "(nada)") + "]" + Environment.NewLine);
                    if (ans != "yes") { Say("Error: CancellationError()"); Say("STAGE|enviar"); Say("AUTH|si"); return 1; }
                    File.WriteAllText(mark, "");
                }
                Console.Out.Write("[Installing]  40%\r[Installing] 100%\n");
                Console.Out.Write("[Verifying]  50%\r[Verifying] 100%\n");
                Say("Successfully installed!");
                Say("COMMIT|89abcdef0123456789abcdef0123456789abcdef");
                Say("LISTO: GymTrack nativa quedó instalado.");
                return 0;
            case "setup":
            case "appleid":
                Say("(prueba) ventana de Ubuntu"); return 0;
        }
        return 0;
    }
}
