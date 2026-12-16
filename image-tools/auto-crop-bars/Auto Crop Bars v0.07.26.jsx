#target photoshop
// Auto Crop Bars v0.07.26 - Photoshop front end.
// The work is measured by the standalone app (--analyze); this script applies it to the open image,
// so layers and color profile are kept. Change ENGINE if the app is moved.
(function () {
    var ENGINE = "F:\\Backup\\ChatGPT software\\!windows_apps\\Auto Crop Bars\\Auto Crop Bars v0.07.26.pyw";
    var TIMEOUT_SECONDS = 180; // the first run may have to install Python packages

    // Skew every layer about the canvas centre (no DOM call exists for this).
    function skewDocument(doc, degrees) {
        var onlyBackground = doc.layers.length == 1 && doc.layers[0].isBackgroundLayer;
        var slope = Math.tan(degrees * Math.PI / 180), middle = doc.height.value / 2;
        (function walk(layers) {
            for (var i = 0; i < layers.length; i++) {
                var layer = layers[i];
                if (layer.typename == "LayerSet") { walk(layer.layers); continue; }
                if (layer.isBackgroundLayer) layer.isBackgroundLayer = false;
                doc.activeLayer = layer;
                var b = layer.bounds;
                var centre = (b[1].value + b[3].value) / 2;
                var move = new ActionDescriptor(), shear = new ActionDescriptor(), action = new ActionDescriptor();
                var target = new ActionReference();
                target.putEnumerated(charIDToTypeID("Lyr "), charIDToTypeID("Ordn"), charIDToTypeID("Trgt"));
                action.putReference(charIDToTypeID("null"), target);
                action.putEnumerated(charIDToTypeID("FTcs"), charIDToTypeID("QCSt"), charIDToTypeID("Qcsa"));
                move.putUnitDouble(charIDToTypeID("Hrzn"), charIDToTypeID("#Pxl"), slope * (middle - centre));
                move.putUnitDouble(charIDToTypeID("Vrtc"), charIDToTypeID("#Pxl"), 0);
                action.putObject(charIDToTypeID("Ofst"), charIDToTypeID("Ofst"), move);
                shear.putUnitDouble(charIDToTypeID("Hrzn"), charIDToTypeID("#Ang"), degrees);
                shear.putUnitDouble(charIDToTypeID("Vrtc"), charIDToTypeID("#Ang"), 0);
                action.putObject(charIDToTypeID("Skew"), charIDToTypeID("Pnt "), shear);
                executeAction(charIDToTypeID("Trnf"), action, DialogModes.NO);
            }
        })(doc.layers);
        if (onlyBackground) doc.flatten();
    }

    if (!app.documents.length) { alert("Open an image first."); return; }
    if (!new File(ENGINE).exists) { alert("Auto Crop Bars app not found:\n" + ENGINE); return; }

    var units = app.preferences.rulerUnits;
    app.preferences.rulerUnits = Units.PIXELS;
    var doc = app.activeDocument;
    var base = Folder.temp.fsName + "\\AutoCropBars";
    var image = new File(base + ".bmp"), result = new File(base + ".txt"), launcher = new File(base + ".vbs");

    try {
        var copy = doc.duplicate("AutoCropBars_tmp", true);
        if (copy.mode != DocumentMode.RGB) copy.changeMode(ChangeMode.RGB);
        copy.bitsPerChannel = BitsPerChannelType.EIGHT;
        copy.saveAs(image, new BMPSaveOptions(), true);
        copy.close(SaveOptions.DONOTSAVECHANGES);
        app.activeDocument = doc;

        if (result.exists) result.remove();
        function quoted(text) { return '""' + text + '""'; }
        launcher.open("w");
        launcher.write('CreateObject("WScript.Shell").Run "pythonw ' + quoted(ENGINE) + ' --analyze ' +
            quoted(image.fsName) + ' ' + quoted(result.fsName) + '", 0, False');
        launcher.close();
        launcher.execute(); // runs without a console window

        for (var waited = 0; !result.exists; waited += 200) {
            if (waited >= TIMEOUT_SECONDS * 1000) throw new Error("The app did not answer. Is Python installed?");
            $.sleep(200);
        }
        result.open("r");
        var answer = result.read();
        result.close();
        if (answer.indexOf("ERROR") == 0) throw new Error(answer);

        var v = answer.split(" ");
        var angle = Number(v[0]), width = Number(v[1]), height = Number(v[2]);
        var left = Number(v[3]), top = Number(v[4]), right = Number(v[5]), bottom = Number(v[6]);
        var skew = Number(v[7]);
        if (angle) doc.rotateCanvas(-angle);
        if (skew) skewDocument(doc, skew);
        // The straightened picture sits in the middle of the rotated canvas.
        var x = Math.floor((doc.width.value - width) / 2), y = Math.floor((doc.height.value - height) / 2);
        if (angle || left || top || right < width || bottom < height)
            doc.crop([x + left, y + top, x + right, y + bottom]);
        var turn = Number(v[8]); // counter-clockwise, so the print reads the right way up
        if (turn) {
            var w = doc.width.value, h = doc.height.value;
            doc.rotateCanvas(-turn);
            if (turn % 90) doc.resizeCanvas(w, h, AnchorPosition.MIDDLECENTER); // a disc keeps its size
        }
        return "angle " + angle + ", skew " + skew + ", " + doc.width.value + " x " + doc.height.value;
    } catch (e) {
        alert("Auto Crop Bars: " + e.message);
        return e.message;
    } finally {
        if (image.exists) image.remove();
        if (result.exists) result.remove();
        if (launcher.exists) launcher.remove();
        app.preferences.rulerUnits = units;
    }
})();
