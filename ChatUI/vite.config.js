import solid from "vite-plugin-solid";
export default {
  plugins: [solid()],
  define: { "process.env.NODE_ENV": JSON.stringify("production") },
  build: {
    target: "safari18", outDir: "../Sources/Shini/Web", emptyOutDir: false,
    license: { fileName: "chat-licenses.md" },
    lib: { entry: "chat.jsx", formats: ["iife"], name: "ShiniChat", fileName: () => "chat.js" }
  }
};
