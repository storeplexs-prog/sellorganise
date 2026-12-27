/// A tiny page that joins many PDFs into one with pdf-lib, the same library
/// the label sorter uses.
const mergeHtml = '''
<!doctype html><meta charset="utf-8">
<script src="https://cdnjs.cloudflare.com/ajax/libs/pdf-lib/1.17.1/pdf-lib.min.js"></script>
<script>
function done(x) {
  if (window.flutter_inappwebview) window.flutter_inappwebview.callHandler("merged", x);
  else parent.postMessage(JSON.stringify(x), "*");
}
async function go(list) {
  try {
    const out = await PDFLib.PDFDocument.create();
    for (const b of list) {
      const doc = await PDFLib.PDFDocument.load(b, { ignoreEncryption: true });
      for (const page of await out.copyPages(doc, doc.getPageIndices())) out.addPage(page);
    }
    done({ so: "merged", pdf: await out.saveAsBase64() });
  } catch (e) {
    done({ so: "merged", error: String(e) });
  }
}
window.addEventListener("message", function (e) {
  if (e.source === parent && e.data && e.data.so === "merge") go(e.data.list);
});
</script>
''';
