// wsl.exe de mentira para probar la ventana del instalador en GitHub Actions
// (Windows sin Ubuntu). Contesta como contestaría gymtrack.sh. No es parte del instalador.
using System;
using System.IO;
using System.Linq;

public static class FakeWsl {
    static void Say(string s) { Console.Out.Write(s + "\n"); }

    public static int Main(string[] args) {
        string all = string.Join(" ", args);
        File.AppendAllText(Path.Combine(Path.GetTempPath(), "fake-wsl.log"), all + Environment.NewLine);

        if (args.Contains("-l")) { Say("Ubuntu"); return 0; }
        if (args.Contains("--install")) { return 0; }
        if (all.Contains("cat >")) { Console.In.ReadToEnd(); return 0; }
        if (all.Contains("ip route")) { Say("172.20.0.1"); return 0; }
        // Red NAT normal: esta prueba no imprime NADA (es lo que rompía "Preparar todo").
        if (all.Contains("/dev/tcp/127.0.0.1")) { return 0; }

        int i = Array.FindIndex(args, a => a.EndsWith("gymtrack.sh"));
        if (i < 0) { return 0; }
        string action = i + 1 < args.Length ? args[i + 1] : "check";
        switch (action) {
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
            case "setup":
            case "appleid":
                Say("(prueba) ventana de Ubuntu"); return 0;
        }
        return 0;
    }
}
