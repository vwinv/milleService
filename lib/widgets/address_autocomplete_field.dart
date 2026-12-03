import 'dart:async';

import 'package:flutter/material.dart';
import 'package:milleservices/controllers/geocodingController.dart';
import 'package:milleservices/services/sizeConfig.dart';
import 'package:milleservices/widgets/keyboard_dismiss.dart';

/// Champ adresse avec autocomplétion via backend (Google Places).
class AddressAutocompleteField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final TextStyle labelStyle;
  final TextStyle textfieldStyle;
  final TextStyle placeholderStyle;
  final String placeholder;
  final double height;
  final double width;
  final Color borderColor;
  final Color fillColor;
  final String? Function(String?)? validator;
  final double? biasLat;
  final double? biasLng;
  final ValueChanged<AddressSelection?>? onSelectionChanged;

  /// Faux quand l'adresse vient du GPS : le champ reste affiché mais inactif.
  final bool enabled;

  /// Faux dans une carte déjà encadrée : pas de marge ni de contour interne.
  final bool inset;

  final double? radius;

  const AddressAutocompleteField({
    super.key,
    required this.controller,
    required this.borderColor,
    required this.fillColor,
    required this.label,
    required this.labelStyle,
    required this.placeholder,
    required this.textfieldStyle,
    required this.placeholderStyle,
    required this.height,
    required this.width,
    this.validator,
    this.biasLat,
    this.biasLng,
    this.onSelectionChanged,
    this.enabled = true,
    this.inset = true,
    this.radius,
  });

  @override
  State<AddressAutocompleteField> createState() =>
      _AddressAutocompleteFieldState();
}

class _AddressAutocompleteFieldState extends State<AddressAutocompleteField> {
  final GeocodingController _geocoding = GeocodingController();
  List<AutocompleteSuggestion> _predictions = [];
  bool _loading = false;
  bool _resolvingSelection = false;
  bool _hasSearched = false;
  Timer? _debounce;
  final _focusNode = FocusNode();
  AddressSelection? _selection;
  bool _applyingSelection = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChange);
  }

  void _clearSelection() {
    if (_selection == null) return;
    _selection = null;
    widget.onSelectionChanged?.call(null);
  }

  void _onFocusChange() {
    if (!widget.enabled) return;
    if (!_focusNode.hasFocus) {
      _debounce?.cancel();
      // Laisser le temps au tap sur une suggestion (évite de vider la liste
      // avant que onTap ne parte, si le focus saute un court instant).
      Future<void>.delayed(const Duration(milliseconds: 180), () {
        if (!mounted || _focusNode.hasFocus || _applyingSelection) return;
        setState(() {
          _predictions = [];
          _hasSearched = false;
          _loading = false;
        });
      });
    } else if (widget.controller.text.trim().length >= 2) {
      _fetchSuggestions(widget.controller.text.trim());
    }
  }

  void _onTextChanged(String value) {
    if (_applyingSelection) return;
    final trimmed = value.trim();
    if (_selection != null && trimmed != _selection!.displayName.trim()) {
      _clearSelection();
    }

    _debounce?.cancel();
    if (trimmed.isEmpty) {
      setState(() {
        _predictions = [];
        _hasSearched = false;
        _loading = false;
      });
      return;
    }
    if (trimmed.length < 2) {
      setState(() {
        _predictions = [];
        _hasSearched = false;
        _loading = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () {
      _fetchSuggestions(trimmed);
    });
  }

  Future<void> _fetchSuggestions(String query) async {
    if (!_focusNode.hasFocus) return;
    setState(() {
      _loading = true;
      _hasSearched = false;
    });

    final list = await _geocoding.autocomplete(
      query,
      biasLat: widget.biasLat,
      biasLng: widget.biasLng,
    );
    final suggestions = list.isNotEmpty
        ? list
        : await _geocoding.geocodeFallbackSuggestions(query);

    if (!mounted || !_focusNode.hasFocus) return;
    setState(() {
      _predictions = suggestions;
      _loading = false;
      _hasSearched = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_focusNode.hasFocus) return;
      final ctx = context;
      Scrollable.ensureVisible(
        ctx,
        alignment: 0.15,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  void _showInField(String displayName) {
    _applyingSelection = true;
    widget.controller.value = TextEditingValue(
      text: displayName,
      selection: TextSelection.collapsed(offset: displayName.length),
    );
  }

  Future<void> _onSelectSuggestion(AutocompleteSuggestion suggestion) async {
    final displayName = suggestion.displayName.trim();
    if (displayName.isEmpty) return;
    if (_applyingSelection && _selection?.displayName == displayName) return;
    _debounce?.cancel();
    _applyingSelection = true;
    final placeId = suggestion.placeId?.trim();
    _selection = AddressSelection(
      displayName: displayName,
      placeId: placeId,
      lat: suggestion.lat,
      lng: suggestion.lng,
    );
    _focusNode.unfocus();
    _showInField(displayName);
    setState(() {
      _predictions = [];
      _hasSearched = false;
      _resolvingSelection = true;
    });

    double? lat = suggestion.lat;
    double? lng = suggestion.lng;

    if ((lat == null || lng == null) && placeId != null && placeId.isNotEmpty) {
      final coords = await _geocoding.placeDetails(placeId);
      if (coords != null) {
        lat = coords.lat;
        lng = coords.lng;
      }
    }

    if (!mounted) return;

    _selection = AddressSelection(
      displayName: displayName,
      placeId: placeId,
      lat: lat,
      lng: lng,
    );
    widget.onSelectionChanged?.call(_selection);
    _showInField(displayName);
    setState(() => _resolvingSelection = false);
    _holdChosenAddress(displayName);
  }

  /// Le clavier peut réécrire la saisie juste après le tap. On garde l'adresse choisie.
  void _holdChosenAddress(String displayName) {
    void restore() {
      if (!mounted || !_applyingSelection) return;
      if (widget.controller.text != displayName) {
        _showInField(displayName);
        widget.onSelectionChanged?.call(_selection);
      }
    }

    widget.controller.addListener(restore);
    WidgetsBinding.instance.addPostFrameCallback((_) => restore());
    Future<void>.delayed(const Duration(milliseconds: 400), () {
      widget.controller.removeListener(restore);
      if (mounted) _applyingSelection = false;
    });
  }

  bool get _showSuggestionsPanel {
    if (!widget.enabled || !_focusNode.hasFocus) return false;
    if (widget.controller.text.trim().length < 2) return false;
    return _loading || _hasSearched;
  }

  Widget _buildSuggestionsPanel() {
    Widget content;
    if (_loading && _predictions.isEmpty) {
      content = Padding(
        padding: EdgeInsets.all(SizeConfig.blockSizeHorizontal * 3),
        child: const Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    } else if (_predictions.isEmpty) {
      content = Padding(
        padding: EdgeInsets.all(SizeConfig.blockSizeHorizontal * 3),
        child: const Text(
          'Aucune adresse trouvée',
          style: TextStyle(color: Colors.grey),
        ),
      );
    } else {
      // Pas de onPointerDown : sinon un scroll est pris pour une sélection.
      content = ListView.separated(
        padding: EdgeInsets.zero,
        primary: false,
        shrinkWrap: _predictions.length <= 4,
        itemCount: _predictions.length,
        separatorBuilder: (_, __) => const Divider(height: 1),
        itemBuilder: (context, index) {
          final p = _predictions[index];
          return MetaData(
            metaData: kAddressSuggestionMeta,
            child: ListTile(
              dense: true,
              leading: const Icon(Icons.place_outlined, size: 20),
              title: Text(
                p.displayName,
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.3,
                  color: Color(0xFF020B51),
                  fontWeight: FontWeight.w600,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => _onSelectSuggestion(p),
            ),
          );
        },
      );
    }

    return MetaData(
      metaData: kAddressSuggestionMeta,
      child: NotificationListener<ScrollNotification>(
        // Empêche le scroll parent de fermer le clavier / de prendre le geste.
        onNotification: (notification) => true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 220),
          child: Material(
            color: Colors.white,
            elevation: 2,
            shadowColor: const Color(0x1A020B51),
            borderRadius: const BorderRadius.vertical(
              bottom: Radius.circular(16),
            ),
            clipBehavior: Clip.antiAlias,
            child: content,
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    _focusNode.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  InputBorder _outline({Color? sideColor, bool openBottom = false}) {
    final color = sideColor ?? widget.borderColor;
    final radius =
        widget.radius ??
        (widget.inset ? SizeConfig.blockSizeHorizontal * 10 : 0.0);
    return OutlineInputBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(radius),
        bottom: openBottom ? Radius.zero : Radius.circular(radius),
      ),
      borderSide: color.a == 0 ? BorderSide.none : BorderSide(color: color),
    );
  }

  @override
  Widget build(BuildContext context) {
    final effectiveHeight = widget.height < 48 ? 48.0 : widget.height;
    final showPanel = _showSuggestionsPanel;
    final fieldBorder = _outline(openBottom: showPanel);

    return Padding(
      padding: widget.inset
          ? EdgeInsets.symmetric(
              horizontal: SizeConfig.blockSizeHorizontal * 5,
              vertical: SizeConfig.blockSizeVertical * 1,
            )
          : EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: widget.label.isNotEmpty ? SizeConfig.blockSizeVertical * 1 : 0,
        children: [
          if (widget.label.isNotEmpty)
            Text(widget.label, style: widget.labelStyle),
          SizedBox(
            width: widget.width,
            child: TextFormField(
              controller: widget.controller,
              focusNode: _focusNode,
              readOnly: !widget.enabled,
              style: widget.textfieldStyle,
              validator: widget.validator,
              onChanged: widget.enabled ? _onTextChanged : null,
              decoration: InputDecoration(
                hintText: widget.placeholder,
                hintStyle: widget.placeholderStyle,
                filled: true,
                fillColor: widget.fillColor,
                isDense: false,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: widget.label.isNotEmpty
                      ? SizeConfig.blockSizeHorizontal * 5
                      : SizeConfig.blockSizeHorizontal * 3,
                  vertical: 12,
                ),
                constraints: BoxConstraints(minHeight: effectiveHeight),
                border: fieldBorder,
                enabledBorder: fieldBorder,
                focusedBorder: fieldBorder,
                disabledBorder: fieldBorder,
                errorBorder: _outline(
                  sideColor: Colors.red.shade700,
                  openBottom: showPanel,
                ),
                focusedErrorBorder: _outline(
                  sideColor: Colors.red.shade700,
                  openBottom: showPanel,
                ),
                errorMaxLines: 3,
                errorStyle: TextStyle(
                  color: Colors.red.shade700,
                  fontSize: SizeConfig.blockSizeHorizontal * 2.8,
                  height: 1.25,
                ),
                suffixIcon: _resolvingSelection
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : null,
              ),
            ),
          ),
          if (showPanel)
            SizedBox(width: widget.width, child: _buildSuggestionsPanel()),
        ],
      ),
    );
  }
}
