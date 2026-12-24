import 'now_playing_component_ids.dart';
import 'studio_property.dart';

/// Central catalog for Now Playing customizable components.
///
/// Definitions are declarative and stable-ID based so a future editor can query
/// components/properties without depending on widget class names.
class NowPlayingComponentCatalog {
  const NowPlayingComponentCatalog._();

  static const String scopeId = 'now_playing';

  static const List<StudioComponentDefinition> components =
      <StudioComponentDefinition>[
        _artwork,
        _title,
        _artist,
        _metadata,
        _originBadge,
        _lyricsPeek,
        _progress,
        _transportPrevious,
        _transportPlayPause,
        _transportNext,
        _transportShuffle,
        _transportRepeat,
        _queueButton,
        _favoriteButton,
        _volume,
        _secondaryInfo,
      ];

  static final Map<String, StudioComponentDefinition> _byId =
      <String, StudioComponentDefinition>{
        for (final StudioComponentDefinition def in components) def.id: def,
      };

  static List<StudioComponentDefinition> all() =>
      List<StudioComponentDefinition>.unmodifiable(components);

  static StudioComponentDefinition? byId(String id) => _byId[id];

  static bool isKnownId(String id) => _byId.containsKey(id);

  static bool isEssentialId(String id) =>
      NowPlayingComponentId.essentials.contains(id);

  static List<StudioComponentDefinition> essentials() => components
      .where((StudioComponentDefinition d) => d.essential)
      .toList(growable: false);

  static const StudioComponentDefinition _artwork = StudioComponentDefinition(
    id: NowPlayingComponentId.artwork,
    label: 'Carátula',
    description: 'Imagen/artwork principal de la pista en Now Playing.',
    category: StudioComponentCategory.artwork,
    essential: true,
    canHide: false,
    properties: <StudioPropertyDefinition<Object?>>[
      StudioPropertyDefinition.number(
        key: 'scale',
        label: 'Escala',
        description: 'Tamaño relativo dentro de los límites seguros.',
        defaultValue: 1.0,
        min: 0.7,
        max: 1.2,
      ),
      StudioPropertyDefinition.number(
        key: 'cornerRadiusScale',
        label: 'Radio de borde',
        defaultValue: 1.0,
        min: 0.5,
        max: 1.5,
      ),
      StudioPropertyDefinition.number(
        key: 'opacity',
        label: 'Opacidad',
        defaultValue: 1.0,
        min: 0.5,
        max: 1.0,
      ),
      StudioPropertyDefinition.boolean(
        key: 'shadowEnabled',
        label: 'Sombra',
        defaultValue: true,
      ),
      StudioPropertyDefinition.number(
        key: 'shadowIntensity',
        label: 'Intensidad de sombra',
        description: 'Multiplicador sobre la sombra original (1.0 = actual).',
        defaultValue: 1.0,
        min: 0.0,
        max: 2.0,
      ),
      StudioPropertyDefinition.boolean(
        key: 'animationEnabled',
        label: 'Animación',
        defaultValue: true,
      ),
    ],
  );

  static const StudioComponentDefinition _title = StudioComponentDefinition(
    id: NowPlayingComponentId.title,
    label: 'Título',
    description: 'Título de la pista actual.',
    category: StudioComponentCategory.info,
    essential: true,
    canHide: false,
    properties: <StudioPropertyDefinition<Object?>>[
      StudioPropertyDefinition.number(
        key: 'scale',
        label: 'Escala',
        defaultValue: 1.0,
        min: 0.8,
        max: 1.4,
      ),
      StudioPropertyDefinition.number(
        key: 'opacity',
        label: 'Opacidad',
        defaultValue: 1.0,
        min: 0.5,
        max: 1.0,
      ),
      StudioPropertyDefinition.enumValue(
        key: 'alignment',
        label: 'Alineación',
        defaultValue: 'center',
        enumValues: <String>['left', 'center', 'right'],
      ),
      StudioPropertyDefinition.integer(
        key: 'maxLines',
        label: 'Máx. líneas',
        defaultValue: 2,
        min: 1,
        max: 3,
      ),
      StudioPropertyDefinition.colorArgb(
        key: 'colorArgb',
        label: 'Color',
        defaultValue: null,
        description: 'Null = usar color del tema.',
      ),
    ],
  );

  static const StudioComponentDefinition _artist = StudioComponentDefinition(
    id: NowPlayingComponentId.artist,
    label: 'Artista',
    description: 'Nombre del artista de la pista actual.',
    category: StudioComponentCategory.info,
    essential: true,
    canHide: false,
    properties: <StudioPropertyDefinition<Object?>>[
      StudioPropertyDefinition.number(
        key: 'scale',
        label: 'Escala',
        defaultValue: 1.0,
        min: 0.8,
        max: 1.4,
      ),
      StudioPropertyDefinition.number(
        key: 'opacity',
        label: 'Opacidad',
        defaultValue: 0.72,
        min: 0.35,
        max: 1.0,
      ),
      StudioPropertyDefinition.enumValue(
        key: 'alignment',
        label: 'Alineación',
        defaultValue: 'center',
        enumValues: <String>['left', 'center', 'right'],
      ),
      StudioPropertyDefinition.integer(
        key: 'maxLines',
        label: 'Máx. líneas',
        defaultValue: 1,
        min: 1,
        max: 2,
      ),
      StudioPropertyDefinition.colorArgb(
        key: 'colorArgb',
        label: 'Color',
        defaultValue: null,
      ),
    ],
  );

  static const StudioComponentDefinition _metadata = StudioComponentDefinition(
    id: NowPlayingComponentId.metadata,
    label: 'Metadatos',
    description: 'Formato/bitrate/frecuencia cuando la pista los aporta.',
    category: StudioComponentCategory.info,
    essential: false,
    canHide: true,
    properties: <StudioPropertyDefinition<Object?>>[
      StudioPropertyDefinition.boolean(
        key: 'visible',
        label: 'Visible',
        defaultValue: true,
      ),
      StudioPropertyDefinition.number(
        key: 'scale',
        label: 'Escala',
        defaultValue: 1.0,
        min: 0.8,
        max: 1.3,
      ),
      StudioPropertyDefinition.number(
        key: 'opacity',
        label: 'Opacidad',
        defaultValue: 0.66,
        min: 0.3,
        max: 1.0,
      ),
      StudioPropertyDefinition.enumValue(
        key: 'alignment',
        label: 'Alineación',
        defaultValue: 'center',
        enumValues: <String>['left', 'center', 'right'],
      ),
    ],
  );

  static const StudioComponentDefinition _originBadge =
      StudioComponentDefinition(
        id: NowPlayingComponentId.originBadge,
        label: 'Origen',
        description: 'Insignia Local/Descargada/Streaming de la pista.',
        category: StudioComponentCategory.info,
        essential: false,
        canHide: true,
        properties: <StudioPropertyDefinition<Object?>>[
          StudioPropertyDefinition.boolean(
            key: 'visible',
            label: 'Visible',
            defaultValue: true,
          ),
          StudioPropertyDefinition.number(
            key: 'scale',
            label: 'Escala',
            defaultValue: 1.0,
            min: 0.8,
            max: 1.2,
          ),
          StudioPropertyDefinition.number(
            key: 'opacity',
            label: 'Opacidad',
            defaultValue: 1.0,
            min: 0.4,
            max: 1.0,
          ),
        ],
      );

  static const StudioComponentDefinition _lyricsPeek =
      StudioComponentDefinition(
        id: NowPlayingComponentId.lyricsPeek,
        label: 'Acceso a letras',
        description:
            'Botón discreto para abrir letras debajo de la información.',
        category: StudioComponentCategory.actions,
        essential: false,
        canHide: true,
        properties: <StudioPropertyDefinition<Object?>>[
          StudioPropertyDefinition.boolean(
            key: 'visible',
            label: 'Visible',
            defaultValue: true,
          ),
          StudioPropertyDefinition.number(
            key: 'opacity',
            label: 'Opacidad',
            defaultValue: 0.72,
            min: 0.3,
            max: 1.0,
          ),
        ],
      );

  static const StudioComponentDefinition _progress = StudioComponentDefinition(
    id: NowPlayingComponentId.progress,
    label: 'Barra de progreso',
    description: 'Progreso de reproducción y tiempos.',
    category: StudioComponentCategory.playback,
    essential: true,
    canHide: false,
    properties: <StudioPropertyDefinition<Object?>>[
      StudioPropertyDefinition.number(
        key: 'scale',
        label: 'Escala',
        defaultValue: 1.0,
        min: 0.8,
        max: 1.3,
      ),
      StudioPropertyDefinition.number(
        key: 'opacity',
        label: 'Opacidad',
        defaultValue: 1.0,
        min: 0.5,
        max: 1.0,
      ),
      StudioPropertyDefinition.boolean(
        key: 'showTimes',
        label: 'Mostrar tiempos',
        defaultValue: true,
      ),
      StudioPropertyDefinition.colorArgb(
        key: 'accentColorArgb',
        label: 'Color de progreso',
        defaultValue: null,
        description: 'Null = usar color del tema/config actual.',
      ),
    ],
  );

  static const StudioComponentDefinition _transportPrevious =
      StudioComponentDefinition(
        id: NowPlayingComponentId.transportPrevious,
        label: 'Anterior',
        description: 'Control para ir a la pista anterior.',
        category: StudioComponentCategory.playback,
        essential: true,
        canHide: false,
        properties: <StudioPropertyDefinition<Object?>>[
          StudioPropertyDefinition.number(
            key: 'sizeScale',
            label: 'Tamaño',
            defaultValue: 1.0,
            min: 0.8,
            max: 1.4,
          ),
          StudioPropertyDefinition.number(
            key: 'opacity',
            label: 'Opacidad',
            defaultValue: 1.0,
            min: 0.5,
            max: 1.0,
          ),
        ],
      );

  static const StudioComponentDefinition _transportPlayPause =
      StudioComponentDefinition(
        id: NowPlayingComponentId.transportPlayPause,
        label: 'Reproducir/Pausar',
        description: 'Control principal de reproducción.',
        category: StudioComponentCategory.playback,
        essential: true,
        canHide: false,
        properties: <StudioPropertyDefinition<Object?>>[
          StudioPropertyDefinition.number(
            key: 'sizeScale',
            label: 'Tamaño',
            defaultValue: 1.0,
            min: 0.8,
            max: 1.4,
          ),
          StudioPropertyDefinition.number(
            key: 'emphasis',
            label: 'Énfasis visual',
            defaultValue: 1.0,
            min: 0.5,
            max: 1.0,
          ),
        ],
      );

  static const StudioComponentDefinition _transportNext =
      StudioComponentDefinition(
        id: NowPlayingComponentId.transportNext,
        label: 'Siguiente',
        description: 'Control para ir a la siguiente pista.',
        category: StudioComponentCategory.playback,
        essential: true,
        canHide: false,
        properties: <StudioPropertyDefinition<Object?>>[
          StudioPropertyDefinition.number(
            key: 'sizeScale',
            label: 'Tamaño',
            defaultValue: 1.0,
            min: 0.8,
            max: 1.4,
          ),
          StudioPropertyDefinition.number(
            key: 'opacity',
            label: 'Opacidad',
            defaultValue: 1.0,
            min: 0.5,
            max: 1.0,
          ),
        ],
      );

  static const StudioComponentDefinition _transportShuffle =
      StudioComponentDefinition(
        id: NowPlayingComponentId.transportShuffle,
        label: 'Aleatorio',
        description: 'Control de reproducción aleatoria.',
        category: StudioComponentCategory.playback,
        essential: false,
        canHide: true,
        properties: <StudioPropertyDefinition<Object?>>[
          StudioPropertyDefinition.boolean(
            key: 'visible',
            label: 'Visible',
            defaultValue: true,
          ),
          StudioPropertyDefinition.number(
            key: 'sizeScale',
            label: 'Tamaño',
            defaultValue: 1.0,
            min: 0.8,
            max: 1.3,
          ),
          StudioPropertyDefinition.number(
            key: 'opacity',
            label: 'Opacidad',
            defaultValue: 1.0,
            min: 0.4,
            max: 1.0,
          ),
        ],
      );

  static const StudioComponentDefinition _transportRepeat =
      StudioComponentDefinition(
        id: NowPlayingComponentId.transportRepeat,
        label: 'Repetir',
        description: 'Control de modo de repetición.',
        category: StudioComponentCategory.playback,
        essential: false,
        canHide: true,
        properties: <StudioPropertyDefinition<Object?>>[
          StudioPropertyDefinition.boolean(
            key: 'visible',
            label: 'Visible',
            defaultValue: true,
          ),
          StudioPropertyDefinition.number(
            key: 'sizeScale',
            label: 'Tamaño',
            defaultValue: 1.0,
            min: 0.8,
            max: 1.3,
          ),
          StudioPropertyDefinition.number(
            key: 'opacity',
            label: 'Opacidad',
            defaultValue: 1.0,
            min: 0.4,
            max: 1.0,
          ),
        ],
      );

  static const StudioComponentDefinition _queueButton =
      StudioComponentDefinition(
        id: NowPlayingComponentId.queueButton,
        label: 'Cola',
        description: 'Botón para abrir la cola de reproducción.',
        category: StudioComponentCategory.actions,
        essential: false,
        canHide: true,
        properties: <StudioPropertyDefinition<Object?>>[
          StudioPropertyDefinition.boolean(
            key: 'visible',
            label: 'Visible',
            defaultValue: true,
          ),
          StudioPropertyDefinition.number(
            key: 'opacity',
            label: 'Opacidad',
            defaultValue: 1.0,
            min: 0.4,
            max: 1.0,
          ),
        ],
      );

  static const StudioComponentDefinition _favoriteButton =
      StudioComponentDefinition(
        id: NowPlayingComponentId.favoriteButton,
        label: 'Favorito',
        description: 'Botón de favorito de la pista actual.',
        category: StudioComponentCategory.actions,
        essential: false,
        canHide: true,
        properties: <StudioPropertyDefinition<Object?>>[
          StudioPropertyDefinition.boolean(
            key: 'visible',
            label: 'Visible',
            defaultValue: true,
          ),
          StudioPropertyDefinition.number(
            key: 'opacity',
            label: 'Opacidad',
            defaultValue: 1.0,
            min: 0.4,
            max: 1.0,
          ),
        ],
      );

  static const StudioComponentDefinition _volume = StudioComponentDefinition(
    id: NowPlayingComponentId.volume,
    label: 'Volumen',
    description: 'Control deslizante de volumen.',
    category: StudioComponentCategory.secondary,
    essential: false,
    canHide: true,
    properties: <StudioPropertyDefinition<Object?>>[
      StudioPropertyDefinition.boolean(
        key: 'visible',
        label: 'Visible',
        defaultValue: true,
      ),
      StudioPropertyDefinition.number(
        key: 'scale',
        label: 'Escala',
        defaultValue: 1.0,
        min: 0.8,
        max: 1.2,
      ),
      StudioPropertyDefinition.number(
        key: 'opacity',
        label: 'Opacidad',
        defaultValue: 1.0,
        min: 0.4,
        max: 1.0,
      ),
    ],
  );

  static const StudioComponentDefinition _secondaryInfo =
      StudioComponentDefinition(
        id: NowPlayingComponentId.secondaryInfo,
        label: 'Información secundaria',
        description:
            'Acceso “Más del artista/reproductor” y acciones secundarias.',
        category: StudioComponentCategory.secondary,
        essential: false,
        canHide: true,
        properties: <StudioPropertyDefinition<Object?>>[
          StudioPropertyDefinition.boolean(
            key: 'visible',
            label: 'Visible',
            defaultValue: true,
          ),
          StudioPropertyDefinition.number(
            key: 'opacity',
            label: 'Opacidad',
            defaultValue: 1.0,
            min: 0.4,
            max: 1.0,
          ),
        ],
      );
}
