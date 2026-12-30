/// Métricas compartidas por las listas de Biblioteca.
///
/// Margen inferior común de las listas de Biblioteca. El shell reserva solo el
/// inset del sistema y el mini reproductor vive en el flujo normal; este margen
/// mantiene la última fila alejada del FAB de las páginas de álbum/carpeta y de
/// la zona de gestos en Android. Las listas reutilizadas (pistas, grupo y
/// explorador de carpeta) también se muestran en páginas con FAB, así que se
/// conserva en todas las vistas.
const double libraryListBottomPadding = 120;

/// Margen lateral común de raíces, subcarpetas y pistas.
const double libraryListHorizontalPadding = 16;
