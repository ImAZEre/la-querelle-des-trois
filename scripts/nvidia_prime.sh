# Sourcé par les lanceurs : sur un portable hybride (Intel + NVIDIA), demande au
# pilote NVIDIA de dessiner le jeu. Sans cela, Godot prend l'Intel (c'est voulu
# pour le bureau, pas pour un jeu 3D).
#
# Ne rien exporter si la NVIDIA n'est pas là : le jeu reste sur le GPU disponible.

if [[ -e /dev/nvidia0 ]] && [[ -e /dev/dri/renderD128 || -e /dev/dri/renderD129 ]]; then
	# Délestage PRIME (Wayland / Hyprland / Omarchy en mode Hybrid).
	export __NV_PRIME_RENDER_OFFLOAD=1
	export __GLX_VENDOR_LIBRARY_NAME=nvidia
	export __VK_LAYER_NV_optimus=NVIDIA_only
	# Certains pilotes Mesa tentent nvidia-drm en DRI et affichent
	# « failed to load driver: nvidia-drm » : inoffensif dès que GLX est forcé.
fi
