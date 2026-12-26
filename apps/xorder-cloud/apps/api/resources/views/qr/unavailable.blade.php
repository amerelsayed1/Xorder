{{-- dynamic-qr BR-6: one page for every code that does not lead anywhere. It
     names no restaurant, so a scan never reveals who owns a code. --}}
<!DOCTYPE html>
<html lang="ar" dir="rtl">
<head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta name="robots" content="noindex">
    <title>هذا الرمز غير متاح · This code is not available</title>
    <style>
        body { margin: 0; min-height: 100vh; display: flex; align-items: center; justify-content: center;
               font-family: system-ui, -apple-system, "Segoe UI", Tahoma, Arial, sans-serif;
               background: #f6f6f4; color: #1f2328; }
        main { max-width: 26rem; padding: 2rem 1.5rem; text-align: center; }
        h1 { font-size: 1.25rem; margin: 0 0 .5rem; }
        p { margin: 0 0 1.5rem; color: #57606a; line-height: 1.6; }
        [lang="en"] { direction: ltr; }
    </style>
</head>
<body>
<main>
    <section lang="ar">
        <h1>هذا الرمز غير متاح</h1>
        <p>رمز QR هذا لم يعد يعمل. اطلب من الموظفين القائمة أو رمزاً آخر.</p>
    </section>
    <section lang="en">
        <h1>This code is not available</h1>
        <p>This QR code no longer works. Please ask the staff for the menu or another code.</p>
    </section>
</main>
</body>
</html>
