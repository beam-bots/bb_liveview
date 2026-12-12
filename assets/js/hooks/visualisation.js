// SPDX-FileCopyrightText: 2025 James Harton
//
// SPDX-License-Identifier: Apache-2.0

/**
 * LiveView hook for Three.js robot visualisation.
 * Adapts the BB Kino visualisation for Phoenix LiveView.
 */

import * as THREE from "three";
import { OrbitControls } from "three/addons/controls/OrbitControls.js";
import {
  applySceneTheme,
  buildRobot,
  createScene,
} from "../visualisation/scene_builder.js";
import { sceneTheme } from "../visualisation/theme.js";

/**
 * Auto-frame the camera to fit the robot in view.
 * Uses Z-up coordinate system.
 */
function frameRobot(camera, controls, robot) {
  // Compute bounding box
  const box = new THREE.Box3().setFromObject(robot);
  const center = box.getCenter(new THREE.Vector3());
  const size = box.getSize(new THREE.Vector3());

  // Get the maximum dimension
  const maxDim = Math.max(size.x, size.y, size.z);
  const fov = camera.fov * (Math.PI / 180);
  let cameraDistance = maxDim / (2 * Math.tan(fov / 2));

  // Add some padding
  cameraDistance *= 1.5;

  // Minimum distance
  cameraDistance = Math.max(cameraDistance, 0.5);

  // Position camera for Z-up view (looking from front-right, elevated)
  camera.position.set(
    center.x + cameraDistance * 0.7,
    center.y - cameraDistance * 0.7,
    center.z + cameraDistance * 0.5
  );

  // Ensure Z-up orientation
  camera.up.set(0, 0, 1);

  // Update controls target
  controls.target.copy(center);
  controls.update();
}

/**
 * Read the scene palette from the current theme's design tokens. Each token is
 * resolved through a 2D canvas, which serialises any CSS colour the browser
 * understands (including `oklch()`) to hex or `rgba()`.
 */
function readTheme() {
  const style = getComputedStyle(document.documentElement);
  const context = document.createElement("canvas").getContext("2d");

  const resolve = (token) => {
    const value = style.getPropertyValue(token).trim();
    if (!value) return "";
    context.fillStyle = "#000000";
    context.fillStyle = value;
    return context.fillStyle;
  };

  return sceneTheme({
    feed: resolve("--bb-feed"),
    line: resolve("--bb-line"),
    lineStrong: resolve("--bb-line-strong"),
  });
}

export const Visualisation = {
  mounted() {
    this.initVisualisation();
  },

  destroyed() {
    this.cleanup();
  },

  initVisualisation() {
    let topology = null;
    let positions = {};

    try {
      topology = JSON.parse(this.el.dataset.topology || "null");
      positions = JSON.parse(this.el.dataset.positions || "{}");
    } catch (e) {
      console.error("Failed to parse visualisation data:", e);
      this.showError("Failed to load robot data");
      return;
    }

    const width = this.el.clientWidth || 1;
    const height = this.el.clientHeight || 1;

    this.renderer = new THREE.WebGLRenderer({ antialias: true });
    this.renderer.setSize(width, height, false);
    this.renderer.setPixelRatio(window.devicePixelRatio);
    this.renderer.shadowMap.enabled = true;
    this.renderer.shadowMap.type = THREE.PCFSoftShadowMap;
    this.el.replaceChildren(this.renderer.domElement);

    const { scene, camera } = createScene(width, height, readTheme());
    this.scene = scene;
    this.camera = camera;

    // IMPORTANT: camera.up must be set BEFORE creating OrbitControls
    this.camera.up.set(0, 0, 1);

    this.controls = new OrbitControls(this.camera, this.renderer.domElement);
    this.controls.enableDamping = true;
    this.controls.dampingFactor = 0.05;
    this.controls.target.set(0, 0, 0);
    this.controls.update();

    this.robot = null;
    if (topology) {
      this.robot = buildRobot(topology, positions);
      this.scene.add(this.robot);
      frameRobot(this.camera, this.controls, this.robot);
    }

    this.initialCameraPosition = this.camera.position.clone();
    this.initialControlsTarget = this.controls.target.clone();

    this.onResetView = () => {
      this.camera.position.copy(this.initialCameraPosition);
      this.controls.target.copy(this.initialControlsTarget);
      this.controls.update();
    };
    this.el.addEventListener("bb:reset-view", this.onResetView);

    this.animationId = null;
    this.animate();

    this.handleEvent("positions_updated", ({ positions }) => {
      if (this.robot && positions) {
        this.robot.setJointValues(positions);
      }
    });

    this.resizeObserver = new ResizeObserver(([entry]) => {
      const { width, height } = entry.contentRect;
      if (width > 0 && height > 0) {
        this.camera.aspect = width / height;
        this.camera.updateProjectionMatrix();
        this.renderer.setSize(width, height, false);
      }
    });
    this.resizeObserver.observe(this.el);

    this.themeObserver = new MutationObserver(() => {
      applySceneTheme(this.scene, readTheme());
    });
    this.themeObserver.observe(document.documentElement, {
      attributes: true,
      attributeFilter: ["data-theme"],
    });
  },

  animate() {
    this.animationId = requestAnimationFrame(() => this.animate());
    this.controls.update();
    this.renderer.render(this.scene, this.camera);
  },

  showError(message) {
    const error = document.createElement("div");
    error.className = "bb-error-message";
    error.setAttribute("role", "alert");
    error.textContent = message;
    this.el.replaceChildren(error);
  },

  cleanup() {
    if (this.animationId) {
      cancelAnimationFrame(this.animationId);
      this.animationId = null;
    }
    if (this.resizeObserver) {
      this.resizeObserver.disconnect();
      this.resizeObserver = null;
    }
    if (this.themeObserver) {
      this.themeObserver.disconnect();
      this.themeObserver = null;
    }
    if (this.onResetView) {
      this.el.removeEventListener("bb:reset-view", this.onResetView);
      this.onResetView = null;
    }
    if (this.controls) {
      this.controls.dispose();
      this.controls = null;
    }
    // Three.js does not free GPU memory when a scene is dropped: every
    // geometry, material and texture holds a buffer until it is disposed by
    // hand. This hook is mounted again every time the view is switched back
    // to, so skipping this leaks a robot's worth of buffers per visit.
    if (this.scene) {
      this.disposeScene(this.scene);
      this.scene = null;
    }
    if (this.renderer) {
      this.renderer.dispose();
      this.renderer.forceContextLoss?.();
      this.renderer.domElement?.remove();
      this.renderer = null;
    }
    this.robot = null;
    this.camera = null;
  },

  disposeScene(scene) {
    scene.traverse((object) => {
      object.geometry?.dispose();

      const materials = Array.isArray(object.material)
        ? object.material
        : object.material
          ? [object.material]
          : [];

      for (const material of materials) {
        for (const value of Object.values(material)) {
          if (value && value.isTexture) {
            value.dispose();
          }
        }
        material.dispose();
      }
    });

    scene.clear();
  },
};
