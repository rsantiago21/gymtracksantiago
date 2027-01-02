// Usa la app en el iPhone simulado como una persona: toca, escribe, graba una
// ruta con el GPS simulado. Cada paso deja una foto; si algo no está, la prueba
// falla y deja anotado qué había en la pantalla.
import XCTest

final class Recorrido: XCTestCase {
    let app = XCUIApplication(), out = "/tmp/gymtrack-recorrido"
    var step = 0, test = ""

    override func setUp() {
        continueAfterFailure = true
        test = String(name.split(separator: " ").last?.dropLast() ?? "x")
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
    }
    // Si una prueba falla grabando, la ruta queda en curso (así tiene que ser): se descarta, para que no fallen las que siguen.
    override func tearDown() {
        guard (testRun?.failureCount ?? 0) > 0, ["Ruta", "Correr"].contains(where: test.contains) else { return }
        open("entrenar", env: ["GYMTRACK_GPS": "1"])
        guard tap("Ruta en curso", optional: true, wait: 3) else { return }
        sleep(2)
        for b in ["Terminar", "Descartar ruta", "Descartar"] { tap(b, exact: b != "Descartar ruta", optional: true) }
    }
    func open(_ screen: String = "", env: [String: String] = [:]) {
        app.launchEnvironment = ["GYMTRACK_DEMO": "1", "GYMTRACK_PANTALLA": screen].merging(env) { $1 }
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20)); sleep(2)
    }
    func shot(_ what: String) {
        step += 1
        try? XCUIScreen.main.screenshot().image.jpegData(compressionQuality: 0.6)?.write(to: URL(fileURLWithPath: "\(out)/\(test)-\(String(format: "%02d", step))-\(what).jpg"))
    }
    func find(_ label: String, exact: Bool = false, in q: XCUIElementQuery? = nil, wait: Double = 6) -> XCUIElement? {
        let p = exact ? NSPredicate(format: "label == %@", label) : NSPredicate(format: "label CONTAINS[c] %@", label)
        let end = Date().addingTimeInterval(wait)
        repeat {
            for query in [q ?? app.buttons, app.otherElements.buttons, app.staticTexts, app.switches] {
                for e in query.matching(p).allElementsBoundByIndex.reversed() where e.exists && e.isHittable { return e }
            }
            usleep(300_000)
        } while Date() < end
        return nil
    }
    @discardableResult
    func tap(_ label: String, exact: Bool = false, optional: Bool = false, wait: Double = 6, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        guard let e = find(label, exact: exact, wait: wait) else {
            if !optional {
                shot("FALTA"); try? app.debugDescription.write(toFile: "\(out)/\(test)-\(step)-FALTA-\(label.prefix(12)).txt", atomically: true, encoding: .utf8)
                XCTFail("No encontré \"\(label)\"", file: file, line: line)
            }
            return false
        }
        e.tap(); usleep(900_000); return true
    }
    // Lleva un botón de una lista a la vista, de a poco y sin envión: un swipe a veces lo pasa de largo.
    func bring(_ label: String) {
        let e = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", label)).firstMatch
        for _ in 0..<15 {
            if e.waitForExistence(timeout: 1), e.isHittable { return }
            let above = e.exists && e.frame.midY < app.frame.height * 0.55
            let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: above ? 0.55 : 0.75))
            let to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: above ? 0.75 : 0.55))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2)
        }
    }
    func type(_ text: String, _ field: String, clear: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
        let p = NSPredicate(format: "label CONTAINS[c] %@ OR placeholderValue CONTAINS[c] %@", field, field)
        for q in [app.textFields, app.searchFields, app.textViews] {
            guard let e = q.matching(p).allElementsBoundByIndex.first(where: { $0.isHittable }) else { continue }
            e.tap(); usleep(500_000)
            if clear, let v = e.value as? String { e.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: v.count + 2)) }
            e.typeText(text); usleep(500_000); return
        }
        shot("FALTA"); try? app.debugDescription.write(toFile: "\(out)/\(test)-\(step)-FALTA-\(field.prefix(12)).txt", atomically: true, encoding: .utf8)
        XCTFail("No encontré el campo \"\(field)\"", file: file, line: line)
    }
    // Tocar el título cierra el teclado, como tocar cualquier lugar vacío.
    func closeKeyboard(_ title: String) { if app.keyboards.count > 0 { app.staticTexts[title].firstMatch.tap(); usleep(700_000) } }
    func see(_ text: String, wait: Double = 6, file: StaticString = #filePath, line: UInt = #line) {
        let p = NSPredicate(format: "label CONTAINS[c] %@ OR value CONTAINS[c] %@", text, text)
        let ok = app.descendants(matching: .any).matching(p).firstMatch.waitForExistence(timeout: wait)
        if !ok { shot("NO-SE-VE"); try? app.debugDescription.write(toFile: "\(out)/\(test)-\(step)-NOSEVE.txt", atomically: true, encoding: .utf8) }
        XCTAssertTrue(ok, "No se ve \"\(text)\"", file: file, line: line)
    }

    func testEntreno() {
        open("entrenar")
        tap("Empezar rutina"); shot("ver-rutina")
        tap("Empezar", exact: true); shot("entrenando")
        tap("Marcar serie 1 como hecha"); shot("serie-hecha")
        tap("Saltar", optional: true)
        tap("Marcar serie 2 como hecha"); shot("descanso")
        tap("+15", optional: true)
        tap("Ejercicio", exact: true, optional: true); shot("agregar")
        tap("Cancelar", optional: true)
        tap("Inicio", exact: true); shot("barra-en-inicio")
        // Cerrar y abrir: el entreno sigue ahí.
        tap("Entrenar", exact: true)
        tap("Terminar"); shot("terminar")
        tap("Guardar entreno"); shot("resumen"); see("Entreno terminado")
        tap("Listo", exact: true)
        tap("Más", exact: true); tap("Historial"); shot("historial")
    }
    // Contar los segundos de una serie: hasta cero y parando antes.
    func testContar() {
        open("entrenar-curso-plancha")
        type("5", "Segundos", clear: true); app.staticTexts["Plancha"].firstMatch.tap(); sleep(1); shot("plancha")
        tap("Contar los segundos"); shot("preparate")
        see("Descanso", wait: 20); shot("hecha"); see("Desmarcar serie 1")
        // Larga, para que no llegue a cero sola mientras la prueba busca el botón.
        open("entrenar-curso-plancha")
        type("300", "Segundos", clear: true); app.staticTexts["Plancha"].firstMatch.tap(); sleep(1)
        tap("Contar los segundos"); sleep(5); tap("Parar"); shot("parada"); see("Descanso")
    }
    // Calentar y cambiar de ejercicio con la máquina ocupada.
    func testCambiar() {
        open("entrenar-curso-calentar"); shot("calentamiento")
        tap("Calentamiento"); see("Serie 1 de 5", wait: 20); shot("calentado")

        open("entrenar-curso-cambiar"); shot("mismos-musculos")
        tap("Prensa de piernas"); sleep(2); shot("cambiado")
        tap("Ver entreno")
        bring("Opciones de Remo con barra")
        tap("Opciones de Remo con barra"); tap("Cambiar ejercicio"); sleep(1)
        type("jalon", "Buscar ejercicio"); tap("Jalón al pecho"); sleep(2); shot("con-series-hechas")
        tap("Dejarlas ahí"); sleep(1); shot("partido"); see("Jalón al pecho")
    }
    // Corregir un entreno guardado y la copia de seguridad.
    func testCorregir() {
        open("historial-detalle"); sleep(2)
        for _ in 0..<4 where find("Corregir", exact: true, wait: 1) == nil { app.swipeUp() }
        tap("Corregir", exact: true); sleep(1); shot("corregir")
        type("12", "Reps", clear: true); app.staticTexts["Corregir entreno"].firstMatch.tap(); sleep(1); shot("corregido")
        for _ in 0..<5 where find("Guardar cambios", wait: 1) == nil { app.swipeUp() }
        tap("Guardar cambios"); sleep(2); shot("guardado")
        for _ in 0..<4 where find("kg × 12", wait: 1) == nil { app.swipeDown() }
        see("kg × 12"); shot("quedo")                    // el peso de ejemplo cambia según el día
    }
    // La copia de seguridad: arma el archivo y abre la hoja de compartir.
    func testCopia() {
        open("ajustes-copia"); sleep(2); shot("copia")
        let b = app.buttons["Guardar copia"].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 30)); b.tap(); sleep(6); shot("copia-lista")
        try? app.debugDescription.write(toFile: "\(out)/\(test)-hoja.txt", atomically: true, encoding: .utf8)
    }
    // Abrirla cerrada del todo, desde su ícono y sin datos de prueba: tiene que pasar del logo a la entrada.
    func testAbrirDesdeElIcono() {
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for vez in 1...3 {
            app.terminate(); sleep(1); XCUIDevice.shared.press(.home); sleep(2)
            let icon = home.icons.matching(NSPredicate(format: "label == 'GymTrack'")).allElementsBoundByIndex.first { $0.isHittable }
            if let icon { icon.tap() } else { home.swipeLeft(); sleep(1); home.icons["GymTrack"].firstMatch.tap() }
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20)); see("Iniciar sesión", wait: 20); shot("vez-\(vez)")
        }
    }
    // Los widgets en cada estado (toca entrenar, hecho, descanso, sin datos), en oscuro y en claro.
    func testDibujosWidgets() {
        for tema in ["black", "light"] {
            open("widgets", env: ["GYMTRACK_TEMA": tema]); shot("\(tema)-arriba")
            for n in 1...3 { app.swipeUp(velocity: .slow); sleep(1); shot("\(tema)-\(n)") }
        }
    }
    // Pone los widgets en la pantalla de inicio como una persona y mira que traigan los datos de la app.
    func testWidgets() {
        open("inicio"); sleep(4)                         // la app les deja los datos
        let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        func dump(_ n: String) { try? home.debugDescription.write(toFile: "\(out)/\(test)-\(n).txt", atomically: true, encoding: .utf8) }
        func press(_ labels: [String], wait: Double = 5) -> Bool {
            let p = NSPredicate(format: labels.map { _ in "label ==[c] %@" }.joined(separator: " OR "), argumentArray: labels), end = Date().addingTimeInterval(wait)
            repeat {
                for q in [home.buttons, home.staticTexts, home.cells, home.otherElements] {
                    if let e = q.matching(p).allElementsBoundByIndex.last(where: { $0.exists && $0.isHittable }) { e.tap(); usleep(1_200_000); return true }
                }
                usleep(300_000)
            } while Date() < end
            return false
        }
        XCUIDevice.shared.press(.home); sleep(1); XCUIDevice.shared.press(.home); sleep(2)
        for page in 0..<3 {                              // un widget de cada uno
            home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(forDuration: 2.2); sleep(1)
            if page == 0 { shot("editar"); dump("editar") }
            if press(["Edit", "Editar"]) { _ = press(["Add Widget", "Agregar widget", "Añadir widget"]) }
            sleep(2); if page == 0 { shot("galeria"); dump("galeria") }
            let search = home.searchFields.firstMatch
            guard search.waitForExistence(timeout: 6) else { shot("SIN-GALERIA"); dump("SIN-GALERIA"); XCTFail("No se abrió la galería de widgets"); return }
            search.tap(); sleep(1); search.typeText("GymTrack"); sleep(2)
            if page == 0 { shot("buscar"); dump("buscar") }
            let hit = home.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH[c] 'GymTrack'")).allElementsBoundByIndex.filter { $0.isHittable && $0.elementType != .searchField && $0.frame.minY > 120 }
            guard let app = hit.first else { shot("SIN-APP"); dump("SIN-APP"); XCTFail("GymTrack no sale en la galería"); return }
            app.tap(); sleep(3)
            // Hoy chico, Hoy mediano, Semana chico, Semana mediano, Accesos.
            for _ in 0..<[1, 2, 4][page] { home.swipeLeft(); sleep(1) }
            shot("elegir-\(page)"); if page == 0 { dump("elegir") }
            let add = home.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Add Widget' OR label CONTAINS[c] 'Agregar widget'")).allElementsBoundByIndex.last { $0.isHittable }
            guard let add else { shot("SIN-BOTON"); dump("SIN-BOTON"); XCTFail("No está el botón de agregar"); return }
            add.tap(); sleep(2)
            _ = press(["Done", "OK", "Listo"], wait: 4)
            XCUIDevice.shared.press(.home); sleep(2)
        }
        sleep(3); shot("inicio-con-widgets"); dump("inicio-con-widgets")
        let all = home.descendants(matching: .any)
        XCTAssertTrue(all.matching(NSPredicate(format: "label CONTAINS 'Cuerpo completo'")).firstMatch.waitForExistence(timeout: 10), "El widget Hoy no trae la rutina de la app")
        // Tocar Rutas en Accesos abre Rutas.
        let rutas = all.matching(NSPredicate(format: "label == 'Abrir Rutas'")).firstMatch
        XCTAssertTrue(rutas.waitForExistence(timeout: 5), "No está el acceso a Rutas")
        rutas.tap(); XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15)); sleep(4); shot("rutas-desde-widget"); see("Nueva ruta")
        // Y tocar Hoy muestra la rutina sin empezarla.
        XCUIDevice.shared.press(.home); sleep(2)
        all.matching(NSPredicate(format: "label CONTAINS 'Cuerpo completo'")).firstMatch.tap()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15)); sleep(4); shot("hoy-desde-widget"); see("Usar la última sesión")
        // Con la app cerrada del todo (y ahí sin datos de prueba): abre igual.
        app.terminate(); sleep(1); XCUIDevice.shared.press(.home); sleep(2)
        rutas.tap(); XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20)); see("Iniciar sesión", wait: 20); shot("abrir-cerrada")
    }
    func testRutina() {
        open("rutinas")
        tap("Nueva rutina"); shot("editor")
        type("Prueba torso", "Upper A")
        tap("Agregar ejercicios"); shot("elegir")
        type("press", "Buscar"); shot("buscar")
        tap("Press"); shot("elegido")
        tap("Agregar", optional: true); shot("con-ejercicio")
        tap("Crear rutina"); sleep(2); shot("guardada")
        tap("Subir el panel"); sleep(2); app.swipeUp(); sleep(1); see("Prueba torso"); shot("en-la-lista")
    }
    // Un entreno escrito se vuelve rutina: se revisa, se crea y se abre con sus series.
    func testEscribir() {
        open("rutinas")
        tap("Nueva rutina"); sleep(1)
        tap("Escribir el entreno"); sleep(1); shot("cuadro")
        type("5 rondas por tiempo:\n10 burpees con salto\n15 hang power clean 40 kg\n20 sentadillas\ncorrer 400 m\n12 cosas raras", "con tus palabras"); shot("escrito")
        tap("Pasar a la rutina"); sleep(2); shot("leido")
        see("Falta elegir 1"); see("Burpee con Salto")
        app.swipeUp(); sleep(1); shot("abajo")
        tap("Quitar 12 cosas raras"); sleep(1); see("5 rondas · Por tiempo")
        app.swipeDown(); app.swipeDown(); sleep(1)
        type("CrossFit viernes", "Upper A"); closeKeyboard("Nueva rutina"); shot("lista")
        tap("Crear", exact: true); sleep(2); shot("guardada")
        tap("Subir el panel"); sleep(2); app.swipeUp(); app.swipeUp(); sleep(1); see("CrossFit viernes"); see("5 × 400 m"); shot("en-la-lista")
        let use = app.buttons.matching(NSPredicate(format: "label == 'Usar'")).allElementsBoundByIndex.last { $0.isHittable }
        use?.tap(); sleep(2); shot("previa"); see("5 × 15 · 40 kg")
        tap("Empezar", exact: true); sleep(2); shot("entreno"); see("Burpee con Salto")
    }
    func testComida() {
        open("comida")
        shot("comida")
        tap("Añadir comida"); shot("ventana")
        type("arroz", "Buscar"); shot("buscar")
        tap("Arroz blanco, cocido"); shot("elegido")
        app.typeText("150"); shot("peso")
        tap("Guardar", exact: true); sleep(2); shot("guardada"); see("150 g")
    }
    // Los recordatorios: encenderlos, recibir el de la merienda con la app cerrada y añadirla desde ahí.
    // El almuerzo de los datos de mentira ya está anotado: su aviso, un minuto antes, no tiene que salir.
    func testRecordatorio() {
        let phone = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        open("comida", env: ["GYMTRACK_AVISOS": "1"])
        bring("Recordatorios de comida"); tap("Recordatorios de comida"); sleep(1); shot("apagados")
        let all = app.switches.matching(NSPredicate(format: "label CONTAINS 'Recordarme'")).firstMatch
        XCTAssertTrue(all.waitForExistence(timeout: 5))
        all.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        let yes = phone.buttons.matching(NSPredicate(format: "label ==[c] 'Allow' OR label ==[c] 'Permitir'")).firstMatch
        if yes.waitForExistence(timeout: 10) { shot("permiso"); yes.tap() }
        sleep(2); see("Merienda"); shot("encendidos")
        XCUIDevice.shared.press(.home)
        func notice(_ meal: String) -> XCUIElement { phone.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "tu \(meal)")).firstMatch }
        let end = Date().addingTimeInterval(140)
        var lunch = false
        while Date() < end, !notice("merienda").exists { if notice("almuerzo").exists { lunch = true }; usleep(400_000) }
        shot("aviso")
        XCTAssertFalse(lunch, "Avisó el almuerzo, que ya estaba anotado")
        guard notice("merienda").exists else { XCTFail("No llegó el aviso de la merienda"); return }
        notice("merienda").tap(); sleep(4); shot("anadir"); see("Merienda")
        type("arroz", "Buscar"); tap("Arroz blanco, cocido"); app.typeText("150")
        tap("Guardar", exact: true); sleep(2); shot("guardada"); see("150 g")
    }
    // El plan de comida entero: preguntas, cambiar un plato, anotarlo, y pegar un texto.
    func testPlanComida() {
        open("comida-plan-nuevo")
        tap("Según mi meta"); sleep(1); shot("preguntas")
        tap("Cerdo", exact: true); app.swipeUp(); sleep(1); shot("abajo")
        tap("Ver mi plan"); sleep(2); shot("plan"); see("calorías, con lo anotado"); see("Anotado")
        app.swipeUp(); sleep(1); shot("plan-abajo")
        tap("Cambiar cena por otro plato"); sleep(1); shot("cambiado")
        tap("Añadir cena a lo de hoy"); sleep(1); shot("anadido")
        see("Quedó anotado: cena"); tap("Deshacer"); sleep(1); shot("deshecho")
        app.swipeDown(velocity: .slow); sleep(1)                              // una sola vez: arriba del todo, otra cierra la ventana
        tap("Día siguiente"); sleep(1); see("Mañana"); shot("manana")
        app.swipeUp(); app.swipeUp(); sleep(1); tap("Cambiar el plan"); sleep(1)
        tap("Pegar un plan"); sleep(1); shot("texto")
        type("Lunes a viernes\nDesayuno: 3 huevos, 2 tortillas\nCena: 150 g de atun, sopa azteca\nFin de semana\nDesayuno: 1 taza de avena\nCena: sopa azteca", "Texto del plan"); shot("escrito")
        closeKeyboard("Plan de comida"); tap("Pasar al plan"); sleep(2); shot("leido"); see("Faltan revisar 2")
        tap("No lo encontré"); sleep(2); shot("elegir")
        closeKeyboard("Elegir alimento"); tap("Poner sus números"); sleep(1)
        type("12", "0"); shot("numeros")
        closeKeyboard("Elegir alimento"); tap("Listo", exact: true); sleep(2); shot("listo"); see("Todo listo")
        app.swipeUp(); app.swipeUp(); sleep(1); tap("Usar este plan"); sleep(2); shot("plan-texto"); see("Anotado")
        tap("Cerrar"); sleep(1); see("Plan:"); shot("comida")
    }
    // El coach propone la meta y se aplica con un toque.
    func testCoachMeta() {
        open("coach-meta"); shot("propuesta"); see("Corte de")
        tap("Aplicar", exact: true); sleep(1); shot("aplicada"); see("Meta aplicada")
        tap("Deshacer"); sleep(1); see("Aplicar")
    }
    // Un producto propio: la etiqueta leída de una foto, y otro escrito a mano.
    func testProducto() {
        open("comida-etiqueta"); sleep(4); shot("leida")
        see("Leída"); see("Por 100 g: 466,7 kcal · 8,3 g proteína · 66,7 g carbos · 18,3 g grasa", wait: 12)
        tap("Guardar producto"); shot("sin-nombre"); see("Poné el nombre")
        app.typeText("Galletas de la etiqueta"); tap("Guardar", exact: true); sleep(2); shot("agregado"); see("Galletas de la etiqueta")
        app.typeText("2"); sleep(1); shot("cantidad"); see("280\u{00a0}kcal")
        tap("Guardar", exact: true); sleep(2); shot("anotado")
        tap("Añadir comida"); sleep(1)
        type("galletas de", "Buscar"); sleep(1); shot("buscar"); see("Tuyo")
        tap("Producto nuevo, foto"); sleep(1); shot("nuevo"); see("Foto de la etiqueta")
        type("99", "Calorías"); type("50", "La porción pesa"); type("836", "Calorías"); type("10", "Proteína"); type("30", "Carbohidratos"); type("4", "Grasa total"); shot("escrito")
        closeKeyboard("Producto nuevo"); sleep(1); shot("aviso"); see("parece estar en kJ"); tap("kJ", exact: true); sleep(1); shot("en-kj"); see("Por 100 g: 399,6 kcal")
    }
    func testApnea() {
        open("apnea")
        shot("apnea")
        tap("Tablas"); shot("tablas")
        tap("Hacer la tabla", optional: true); shot("previa")
        tap("Avisos"); sleep(1); see("Antes de aguantar"); shot("avisos"); tap("Cerrar"); sleep(1)
        tap("Empezar", optional: true); sleep(4); see("Relajación"); shot("relajacion")
        tap("Empezar la tabla ya"); sleep(2); see("Ronda 1"); shot("sesion")
        tap("Apagar la voz"); shot("sin-voz"); tap("Encender la voz")
        tap("Pausa", optional: true); shot("pausa")
    }
    // Los cuatro botones de Apnea, entrando como una persona: desde Entrenar.
    func testApneaBotones() {
        open("entrenar", env: ["GYMTRACK_APNEA": "vacia"])
        for (b, page) in [("Prueba de récord", "alguien cerca"), ("Tablas", "récord"), ("Historial", "Todavía no hay sesiones"), ("Anotar récord", "Si ya sabés tu apnea")] {
            tap("Apnea", exact: true); sleep(1); shot("menu")
            tap(b); sleep(1); see(page); shot(b.replacingOccurrences(of: " ", with: "-"))
            tap("Volver", exact: true); sleep(1); tap("Volver", exact: true); sleep(1)
        }
    }
    // Coach y Calculadora flotan en todas las secciones, sin tapar la barra ni el panel.
    func testFlotantes() {
        open("inicio")
        func check(_ where_: String) {
            for (name, title) in [("Coach", "Tu asistente"), ("Calculadora", "Calculadora")] {
                guard let b = find(name, exact: true, in: app.buttons) else { shot("FALTA"); XCTFail("No está \(name) en \(where_)"); continue }
                XCTAssertGreaterThanOrEqual(min(b.frame.width, b.frame.height), 44)
                for other in ["Inicio", "Entrenar", "Más"] { XCTAssertFalse(b.frame.intersects(app.buttons.matching(NSPredicate(format: "label == %@", other)).allElementsBoundByIndex.last!.frame), "\(name) tapa \(other)") }
                b.tap(); sleep(1); see(title); tap("Cerrar"); sleep(1)
            }
            shot(where_)
        }
        check("inicio")
        // Fijos encima de la barra: no se mueven con el panel.
        func place() -> [CGRect] { ["Coach", "Calculadora"].compactMap { find($0, exact: true, in: app.buttons)?.frame } }
        let down = place()
        XCTAssertEqual(down.count, 2)
        if down.count == 2 {
            XCTAssertLessThan(down[0].midX, 80); XCTAssertGreaterThan(down[1].midX, app.frame.width - 80)
            if let t = find("Inicio", exact: true, in: app.buttons) { XCTAssertLessThan(t.frame.minY - down[0].maxY, 40, "No están pegados a la barra") }
        }
        tap("Subir el panel"); sleep(1); XCTAssertEqual(place(), down, "Se movieron con el panel"); check("panel-arriba")
        for _ in 0..<6 { app.swipeUp(velocity: .fast) }; shot("panel-final"); tap("Bajar el panel"); sleep(1)
        for s in ["Entrenar", "Progreso", "Rutinas"] { tap(s, exact: true); sleep(1); check(s) }
        open("entrenar"); tap("Empezar rutina"); tap("Empezar", exact: true); sleep(1); check("entrenando")
    }
    // Un peso enorme queda en 500 kg, y nada se sale de la pantalla.
    func testCalculadora() {
        open("calculadora-discos")
        func inside(_ w: String) {
            shot(w)
            for b in app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'disco' OR label IN {'Menos', 'Más', 'Máquina'}")).allElementsBoundByIndex where b.exists && b.isHittable {
                XCTAssertGreaterThanOrEqual(b.frame.minX, -1, b.label); XCTAssertLessThanOrEqual(b.frame.maxX, app.frame.width + 1, b.label)
            }
        }
        type("3060", "Peso total", clear: true); closeKeyboard("Calculadora"); see("El máximo es 500 kg"); see("Por lado: 12 × 20"); inside("tope")
        tap("Borrar", exact: true)
        for _ in 0..<17 { find("Sumar disco de 1,25", exact: true)?.tap() }
        see("Ya no caben más discos"); inside("lleno")
        tap("Máquina", exact: true); inside("maquina")
    }
    // La silueta que se arma al abrir, y que después quede todo.
    func testApertura() {
        app.launchEnvironment = ["GYMTRACK_DEMO": "1", "GYMTRACK_PANTALLA": "inicio", "GYMTRACK_INTRO": "1"]
        app.launch()
        let intro = app.descendants(matching: .any)["animacion-apertura"]
        XCTAssertTrue(intro.waitForExistence(timeout: 6), "No salió la animación")
        for i in 0..<4 { shot("cuadro-\(i)") }
        XCTAssertTrue(intro.waitForNonExistence(timeout: 8)); sleep(1); shot("lista")
        XCTAssertNotNil(find("Entrenar", exact: true)); XCTAssertNotNil(find("Coach", exact: true))
    }
    func testAjustes() {
        open("ajustes")
        for t in ["Claro", "Oscuro", "Full black"] { tap(t, exact: true); shot(t.replacingOccurrences(of: " ", with: "-")) }
        tap("Fucsia"); shot("fucsia")
        app.swipeUp(velocity: .slow); app.swipeUp(velocity: .slow); app.swipeUp(velocity: .slow); shot("abajo")
    }
    // Las dos voces grabadas: se elige en Ajustes y habla esa, no la del iPhone.
    func testVoz() {
        open("ajustes", env: ["GYMTRACK_VOZ": "1"])
        // El primer Hombre / Mujer es el de la silueta.
        func who(_ t: String) -> XCUIElement { app.buttons.matching(NSPredicate(format: "label == %@", t)).element(boundBy: 1) }
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)), to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        for _ in 0..<12 where who("Hombre").frame.midY > app.frame.height * 0.8 { from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.2) }
        who("Hombre").tap(); see("Voz grabada, hombre"); shot("hombre"); sleep(4)
        who("Mujer").tap(); see("Voz grabada, mujer"); shot("mujer"); sleep(3)
        open("apnea-sesion", env: ["GYMTRACK_VOZ": "1"]); sleep(2); tap("Tuve que respirar", optional: true); see("Voz grabada", wait: 15); shot("apnea")
    }
    func testMenus() {
        open("inicio")
        app.swipeUp(); shot("panel-inicio")
        for s in ["Perfil", "Ejercicios", "Coach", "Calculadora", "Acerca de"] {
            if !["Coach", "Calculadora"].contains(s) { tap("Más", exact: true) }       // esos dos flotan
            tap(s); shot(s.replacingOccurrences(of: " ", with: "-")); tap("Cerrar"); sleep(1)
            tap("Cerrar", optional: true, wait: 1)
        }
        tap("Progreso", exact: true)
        app.swipeUp(); shot("progreso")
        tap("Subir el panel", optional: true); sleep(1)
        tap("Ejercicios", exact: true, optional: true); shot("progreso-ejercicios")
        // Jalar la lista hacia abajo cierra el panel.
        let a = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)), b = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
        a.press(forDuration: 0.05, thenDragTo: b, withVelocity: .slow, thenHoldForDuration: 0.1); sleep(1)
        see("Subir el panel"); shot("panel-abajo")
    }
    // ---------- Pantalla bloqueada ----------
    let phone = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    func lock() {
        let press = NSSelectorFromString("pressLockButton")
        guard XCUIDevice.shared.responds(to: press) else { XCTFail("Este iPhone simulado no se puede bloquear"); return }
        XCUIDevice.shared.perform(press); sleep(3)
        XCUIDevice.shared.press(.home); sleep(4)          // prende la pantalla, sin desbloquear
    }
    func tapLocked(_ label: String, file: StaticString = #filePath, line: UInt = #line) {
        let p = NSPredicate(format: "label CONTAINS[c] %@", label)
        let q = phone.descendants(matching: .any).matching(p)
        guard q.firstMatch.waitForExistence(timeout: 8), let e = q.allElementsBoundByIndex.last(where: { $0.isHittable }) else {
            shot("FALTA-\(label)"); try? phone.debugDescription.write(toFile: "\(out)/\(test)-\(step)-BLOQUEO.txt", atomically: true, encoding: .utf8)
            XCTFail("No está \"\(label)\" en la pantalla bloqueada", file: file, line: line); return
        }
        e.tap(); sleep(5)
    }
    func allowAsked() {
        for b in ["Allow While Using App", "Allow", "Permitir al usarse la app", "Permitir", "Always Allow", "Permitir siempre"] where phone.buttons[b].exists && phone.buttons[b].isHittable { phone.buttons[b].tap(); sleep(1) }
    }
    func testBloqueoARuta() {
        open("entrenar", env: ["GYMTRACK_GPS": "1"])
        tap("Rutas", exact: true); sleep(2); tap("Nueva ruta"); sleep(3); allowAsked(); tap("Empezar", exact: true); sleep(20); allowAsked()
        lock(); allowAsked(); shot("bloqueada")
        tapLocked("Pausar"); shot("pausada")
        tapLocked("Seguir"); shot("sigue")
        tapLocked("Pausar")
        app.activate(); sleep(3); see("En pausa"); shot("en-la-app")
        tap("Terminar", exact: true); tap("Descartar ruta"); tap("Descartar", exact: true)
    }
    // Al abrir por primera vez, pide la ubicación (recorrido.sh borra el permiso antes).
    func testPermiso() {
        app.resetAuthorizationStatus(for: .location)
        open("inicio", env: ["GYMTRACK_GPS": "1", "GYMTRACK_PERMISOS": "1"])
        let a = phone.alerts.firstMatch
        XCTAssertTrue(a.waitForExistence(timeout: 12), "No pidió la ubicación al abrir"); shot("pregunta")
        XCTAssertTrue(a.label.localizedCaseInsensitiveContains("loca") || a.label.localizedCaseInsensitiveContains("ubica"), "La primera pregunta no es la ubicación: \(a.label)")
        allowAsked(); sleep(2); shot("despues"); allowAsked()
    }
    func testBloqueoEntreno() {
        open("entrenar", env: ["GYMTRACK_VIVO": "1"])
        tap("Empezar rutina"); tap("Empezar", exact: true); sleep(1); allowAsked()
        tap("Marcar serie 1 como hecha"); sleep(2); allowAsked()
        lock(); allowAsked(); shot("descanso")
        tapLocked("15 segundos más"); shot("mas-15")
        tapLocked("Serie hecha"); shot("serie-hecha")
        app.activate(); sleep(3); shot("en-la-app"); see("Desmarcar serie 2") // la que se marcó con el teléfono bloqueado
    }
    // La apnea: la fase, el tiempo y la ronda, y que cambie de fase con el teléfono bloqueado.
    func testBloqueoApnea() {
        open("apnea-sesion", env: ["GYMTRACK_VIVO": "1"]); sleep(2); allowAsked(); shot("en-la-app")
        lock(); allowAsked(); shot("bloqueada")
        let round = phone.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'Ronda'")).firstMatch
        XCTAssertTrue(round.waitForExistence(timeout: 8), "No está la apnea en la pantalla bloqueada")
        sleep(75); XCUIDevice.shared.press(.home); sleep(2); shot("mas-tarde")
        app.activate(); sleep(2); shot("de-vuelta")
    }
    // La grabación de verdad, con el GPS simulado que se mueve (ver recorrido.sh).
    func testRuta() {
        open("entrenar", env: ["GYMTRACK_GPS": "1"])
        tap("Rutas", exact: true); sleep(3); shot("inicio")
        tap("Ver el mapa de senderos"); sleep(9); shot("mapa-senderos")
        tap("Ver el satélite"); sleep(2)
        tap("Abrir ruta"); shot("abrir"); tap("Cerrar")
        tap("Nueva ruta"); sleep(4)
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons
        for b in ["Allow While Using App", "Allow", "Permitir al usarse la app", "Permitir"] where allow[b].exists { allow[b].tap(); sleep(1) }
        shot("listo")
        tap("Caminata"); tap("Empezar", exact: true)
        sleep(45); shot("grabando")
        tap("Punto"); tap("Agua"); type("Río", "Nombre"); closeKeyboard("Nuevo punto"); shot("punto"); tap("Guardar punto")
        tap("GymTrack"); shot("salir"); tap("Volver", exact: true); shot("barra")
        see("Grabando")
        tap("Ruta en curso"); sleep(2)
        XCUIDevice.shared.press(.home); sleep(3); shot("isla"); sleep(10); shot("isla-despues")
        app.activate(); sleep(3); shot("vuelta")
        tap("Pausar"); see("En pausa"); shot("pausa")
        tap("Seguir", exact: true); sleep(10)
        tap("Terminar", exact: true); shot("terminar")
        tap("Guardar", exact: true); sleep(12); shot("guardada")
        see("Distancia")
        app.swipeUp(); sleep(1); shot("ruta-abajo")
    }
    // Correr: crear unas series, en pista y sin mapa. Elegir no empieza nada.
    func testCorrer() {
        open("entrenar", env: ["GYMTRACK_GPS": "1"])
        tap("Rutas", exact: true); sleep(2); tap("Nueva ruta"); sleep(3); allowAsked(); tap("Correr", exact: true); shot("listo")
        tap("Cambiar"); see("Carrera libre"); shot("elegir"); tap("Crear una"); shot("crear")
        type("Martes", "Nombre"); closeKeyboard("Crear carrera"); tap("Guardar y usar"); sleep(1); see("Martes"); shot("elegida")
        app.switches["Pista, sin mapa"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap(); sleep(1); shot("pista"); see("400 m")
        tap("Empezar", exact: true); sleep(4); see("Calentar"); shot("calentar")
        tap("Apagar la voz"); shot("sin-voz"); tap("Encender la voz")
        tap("Siguiente"); shot("preguntar"); tap("Pasar", exact: true); see("Rápido 1 de 6"); sleep(7); shot("rapido")
        tap("Vuelta", exact: true); see("Descanso"); shot("descanso")
        XCUIDevice.shared.press(.home); sleep(6); shot("isla"); app.activate(); sleep(2); see("Descanso")
        tap("Pausar"); see("En pausa"); shot("pausa"); tap("Seguir", exact: true); sleep(2)
        tap("Terminar", exact: true); shot("terminar"); tap("Guardar", exact: true); sleep(6)
        see("Rápido 1"); see("Pista"); shot("guardada"); app.swipeUp(); sleep(1); shot("guardada-abajo")
    }
    // Las mismas series afuera: con mapa, y en la pantalla bloqueada.
    func testBloqueoCorrer() {
        open("entrenar", env: ["GYMTRACK_GPS": "1"])
        tap("Rutas", exact: true); sleep(2); tap("Nueva ruta"); sleep(3); allowAsked(); tap("Correr", exact: true)
        let track = app.switches["Pista, sin mapa"].firstMatch
        if track.value as? String == "1" { track.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap(); sleep(1) }
        tap("Cambiar"); tap("Crear una"); tap("Guardar y usar"); sleep(1); shot("listo")
        tap("Empezar", exact: true); sleep(8); allowAsked(); see("Calentar"); shot("mapa")
        lock(); allowAsked()
        XCTAssertTrue(phone.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] 'Calentar'")).firstMatch.waitForExistence(timeout: 8), "No está el paso en la pantalla bloqueada")
        sleep(3); shot("bloqueada")
        app.activate(); sleep(3); tap("Terminar", exact: true); tap("Descartar ruta"); tap("Descartar", exact: true)
    }
    // iOS cierra la app grabando: al abrirla sigue ahí, en pausa.
    func testRutaCortada() {
        open("entrenar", env: ["GYMTRACK_GPS": "1"])
        tap("Rutas", exact: true); sleep(2); tap("Nueva ruta"); sleep(3); tap("Empezar", exact: true); sleep(25); shot("antes")
        app.terminate(); sleep(2); app.launch(); sleep(4); shot("despues")
        see("Pausado")
        tap("Ruta en curso"); sleep(3); shot("en-pausa"); tap("Terminar", exact: true); tap("Descartar ruta"); shot("descartar"); tap("Descartar", exact: true); sleep(2); shot("inicio")
    }
    func testRutaGuardada() {
        open("rutas-propia")
        sleep(4); shot("ruta")
        app.swipeUp(); sleep(1); shot("medio")
        tap("Difícil", optional: true); shot("dificultad")
        app.swipeUp(); sleep(1); shot("abajo")
        tap("Escribir una nota", optional: true); type("Buen sendero", "Cómo estuvo"); tap("Guardar", exact: true); see("Buen sendero"); shot("nota")
        tap("Mapa sin señal"); shot("sin-senal"); tap("Cerrar")
        tap("Seguir", exact: true); shot("seguir"); tap("Elegir deporte"); sleep(4); shot("lista-guia")
    }
}
