import 'package:flutter/material.dart';

class ChessLoadingIndicator extends StatefulWidget {
  final String status;

  const ChessLoadingIndicator({super.key, required this.status});

  @override
  State<ChessLoadingIndicator> createState() => _ChessLoadingIndicatorState();
}

class _ChessLoadingIndicatorState extends State<ChessLoadingIndicator>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(seconds: 2),
      vsync: this,
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Rotating Pawn
          RotationTransition(
            turns: _controller,
            child: Container(
              width: 60,
              height: 60,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFF2C2C2C), // Dark background for contrast
                boxShadow: [
                  BoxShadow(
                      color: Colors.black45, blurRadius: 10, spreadRadius: 2)
                ],
              ),
              child: const Text(
                "\u2659", // White Pawn ♙
                style: TextStyle(fontSize: 32, color: Colors.white),
              ),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            widget.status,
            style: const TextStyle(
              fontSize: 16,
              color: Colors.white70,
              fontWeight: FontWeight.w500,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
