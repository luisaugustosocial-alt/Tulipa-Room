import html2canvas from "html2canvas";

export async function downloadElementAsImage(element, filename="documento.png") {
  if (!element) return;
  const canvas = await html2canvas(element, {
    backgroundColor: "#ffffff",
    scale: Math.max(2, Math.min(3, window.devicePixelRatio || 2)),
    useCORS: true,
    logging: false,
    ignoreElements: node => node?.hasAttribute?.("data-html2canvas-ignore")
  });
  const blob = await new Promise(resolve => canvas.toBlob(resolve, "image/png"));
  if (!blob) throw new Error("Não foi possível criar a imagem.");
  const url = URL.createObjectURL(blob);
  const link = document.createElement("a");
  link.href = url;
  link.download = filename.endsWith(".png") ? filename : filename + ".png";
  document.body.appendChild(link);
  link.click();
  link.remove();
  window.setTimeout(() => URL.revokeObjectURL(url), 1500);
}
