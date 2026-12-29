var _includeStatus = Qt.include("../../variables.txt");

function load() {
  return {
    status: _includeStatus.status,
    bgColor: (typeof background_color !== "undefined") ? background_color : "#121212",
    bgAlpha: (typeof background_opacity !== "undefined") ? background_opacity : 1.0,
    bgOutline: (typeof background_outline !== "undefined") ? background_outline : 0,
    glowStyle: (typeof glow_style !== "undefined") ? String(glow_style).toLowerCase() : "ball",
    glowAnimations: (typeof glow_animations !== "undefined") ? glow_animations : true,
    glowAnimationSpeed: (typeof glow_animation_speed !== "undefined") ? glow_animation_speed : 0.25,
    glowOpacity: (typeof glow_opacity !== "undefined") ? glow_opacity : 0.35,
    glowSize: (typeof glow_size !== "undefined") ? glow_size : 0.85,
    selectedOutlineIconColor: (typeof selected_outline_icon_color !== "undefined") ? selected_outline_icon_color : true,
    selectedOutlineDefaultColor: (typeof selected_outline_default_color !== "undefined") ? selected_outline_default_color : "system",
    appGlowPresets: (typeof application_glow_presets !== "undefined") ? application_glow_presets : ({}),
    fontSizeTitle: (typeof font_size_title !== "undefined") ? font_size_title : 16,
    fontSizeCaption: (typeof font_size_caption !== "undefined") ? font_size_caption : 11,
    fontSpacing: (typeof font_spacing !== "undefined") ? font_spacing : 5,
    centerOnScreen: (typeof center_on_screen !== "undefined") ? center_on_screen : false,
    innerCircleSize: (typeof inner_circle_size !== "undefined") ? inner_circle_size : 8.5,
    outerRingSize: (typeof outer_ring_size !== "undefined") ? outer_ring_size : 15,
    sizeMode: (typeof size_mode !== "undefined") ? size_mode : "grow",
    growMinSize: (typeof grow_minimum_size !== "undefined") ? grow_minimum_size : 0.65,
    growMaxSize: (typeof grow_maximum_size !== "undefined") ? grow_maximum_size : 1.50,
    growAmount: (typeof grow_amount !== "undefined") ? grow_amount : 0.08,
    selectedPopScale: (typeof selected_thumbnail_scale !== "undefined") ? selected_thumbnail_scale : 1.18,
    closingAnimation: (typeof closing_animation !== "undefined") ? String(closing_animation).toLowerCase() : "pop"
  };
}
