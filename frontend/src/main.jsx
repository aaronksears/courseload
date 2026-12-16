import React from "react";
import ReactDOM from "react-dom/client";
import { BrowserRouter } from "react-router-dom";
import App from "./App.jsx";
import { AuthProvider } from "./context/AuthContext.jsx";
import { DataProvider } from "./context/DataContext.jsx";
import { AppearanceProvider } from "./lib/theme.jsx";
import BohoBackground from "./components/BohoBackground.jsx";
import { LayoutProvider } from "./lib/layout.jsx";
import PaletteSync from "./components/PaletteSync.jsx";
import "./index.css";
import { registerServiceWorker } from "./lib/pwa";

registerServiceWorker();

ReactDOM.createRoot(document.getElementById("root")).render(
  <React.StrictMode>
    <AppearanceProvider>
      <BohoBackground />
      <BrowserRouter>
        <AuthProvider>
          <PaletteSync />
          <DataProvider>
            <LayoutProvider>
              <App />
            </LayoutProvider>
          </DataProvider>
        </AuthProvider>
      </BrowserRouter>
    </AppearanceProvider>
  </React.StrictMode>
);
