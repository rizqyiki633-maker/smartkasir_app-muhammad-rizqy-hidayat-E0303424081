// Layar Riwayat Penjualan & Rekapitulasi Omzet Kasir SmartKasir
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import '../helpers/database_helper.dart';
import '../models/transaksi.dart';

class RiwayatTransaksiPage extends StatefulWidget {
  const RiwayatTransaksiPage({super.key});

  @override
  State<RiwayatTransaksiPage> createState() => _RiwayatTransaksiPageState();
}

class _RiwayatTransaksiPageState extends State<RiwayatTransaksiPage> {
  // Format mata uang Rupiah
  final _currency = NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp',
    decimalDigits: 0,
  );

  // Future daftar transaksi dan ringkasan omzet
  late Future<List<Transaksi>> _transaksiFuture;
  late Future<dynamic> _omzetFuture;

  @override
  void initState() {
    super.initState();
    _muatDataRiwayat();
  }

  // Memuat data transaksi dan ringkasan omzet hari ini dari SQLite
  void _muatDataRiwayat() {
    setState(() {
      _transaksiFuture = DatabaseHelper.instance.getAllTransaksi();
      _omzetFuture = DatabaseHelper.instance.getRingkasanOmzetHariIni();
    });
  }

  // Live Tweak 3: Ekspor Rekap Laporan Omzet & Daftar Faktur ke PDF / Print Browser
  Future<void> _eksporLaporanOmzetPdf() async {
    final daftar = await DatabaseHelper.instance.getAllTransaksi();
    final ringkasan = await DatabaseHelper.instance.getRingkasanOmzetHariIni();
    final omzet = ringkasan['total_omzet'] ?? 0.0;
    final totalTrx = ringkasan['total_transaksi'] ?? 0;
    final totalItem = ringkasan['total_item_terjual'] ?? 0;
    final tglCetak = DateFormat('dd MMMM yyyy, HH:mm').format(DateTime.now());

    final rowsHtml =
        daftar
            .map(
              (t) => '''
          <tr>
            <td>${t.nomorFaktur}</td>
            <td>${_formatTanggal(t.tanggalTransaksi)}</td>
            <td>${t.namaKasirOrDefault}</td>
            <td>${t.namaPelanggan ?? 'Pelanggan Umum'}</td>
            <td>${t.metodePembayaran}</td>
            <td style="text-align:right;">${_currency.format(t.totalBelanja)}</td>
          </tr>
        ''',
            )
            .join();

    final html = '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>Laporan Penjualan SmartKasir</title>
  <style>
    body { font-family: Arial, sans-serif; margin: 24px; color: #1f2937; }
    h1 { color: #1E3A8A; margin-bottom: 4px; }
    .sub { color: #6b7280; font-size: 13px; margin-bottom: 16px; }
    .summary { display: flex; gap: 16px; margin-bottom: 20px; }
    .box { border: 1px solid #d1d5db; border-radius: 8px; padding: 12px 16px; flex: 1; }
    .box-title { font-size: 12px; color: #6b7280; }
    .box-val { font-size: 18px; font-weight: bold; color: #1E3A8A; margin-top: 4px; }
    table { width: 100%; border-collapse: collapse; font-size: 12px; }
    th { background: #1E3A8A; color: white; text-align: left; padding: 8px; }
    td { border-bottom: 1px solid #e5e7eb; padding: 8px; }
    @media print { .no-print { display: none; } }
  </style>
</head>
<body onload="window.print()">
  <h1>Laporan Penjualan & Rekap Omzet SmartKasir</h1>
  <div class="sub">Dicetak pada: $tglCetak</div>
  <div class="summary">
    <div class="box"><div class="box-title">Omzet Hari Ini</div><div class="box-val">${_currency.format(omzet)}</div></div>
    <div class="box"><div class="box-title">Transaksi Hari Ini</div><div class="box-val">$totalTrx Faktur</div></div>
    <div class="box"><div class="box-title">Item Terjual Hari Ini</div><div class="box-val">$totalItem Pcs</div></div>
  </div>
  <table>
    <thead>
      <tr>
        <th>No Faktur</th>
        <th>Waktu</th>
        <th>Kasir</th>
        <th>Pelanggan</th>
        <th>Metode</th>
        <th style="text-align:right;">Total</th>
      </tr>
    </thead>
    <tbody>$rowsHtml</tbody>
  </table>
  <p class="no-print" style="margin-top:16px;"><button onclick="window.print()">Cetak / Simpan sebagai PDF</button></p>
</body>
</html>
''';

    final uri = Uri.dataFromString(html, mimeType: 'text/html', encoding: utf8);
    await launchUrl(uri);
  }

  // Live Tweak 3: Cetak Struk Faktur Terpilih ke PDF / Print
  Future<void> _cetakDetailFakturPdf(
    Transaksi trx,
    List<DetailTransaksi> details,
  ) async {
    final rowsHtml =
        details
            .map(
              (d) => '''
          <tr>
            <td>${d.namaProduk}<br><small>${d.jumlahQty} x ${_currency.format(d.hargaSatuan)}</small></td>
            <td style="text-align:right;">${_currency.format(d.subtotal)}</td>
          </tr>
        ''',
            )
            .join();

    final html = '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="utf-8">
  <title>Struk ${trx.nomorFaktur}</title>
  <style>
    body { font-family: 'Courier New', monospace; width: 300px; margin: 20px auto; color: #111; }
    h2, p { text-align: center; margin: 4px 0; }
    hr { border: 1px dashed #444; }
    table { width: 100%; font-size: 13px; border-collapse: collapse; }
    td { padding: 4px 0; vertical-align: top; }
    .bold { font-weight: bold; }
  </style>
</head>
<body onload="window.print()">
  <h2>SMARTKASIR POS</h2>
  <p>Salinan Struk Digital</p>
  <hr>
  <table>
    <tr><td>Faktur</td><td style="text-align:right;">${trx.nomorFaktur}</td></tr>
    <tr><td>Waktu</td><td style="text-align:right;">${_formatTanggal(trx.tanggalTransaksi)}</td></tr>
    <tr><td>Kasir</td><td style="text-align:right;">${trx.namaKasirOrDefault}</td></tr>
    <tr><td>Pelanggan</td><td style="text-align:right;">${trx.namaPelanggan ?? 'Pelanggan Umum'}</td></tr>
    <tr><td>Metode</td><td style="text-align:right;">${trx.metodePembayaran}</td></tr>
  </table>
  <hr>
  <table>$rowsHtml</table>
  <hr>
  <table>
    <tr class="bold"><td>TOTAL</td><td style="text-align:right;">${_currency.format(trx.totalBelanja)}</td></tr>
    <tr><td>Bayar</td><td style="text-align:right;">${_currency.format(trx.nominalBayar)}</td></tr>
    <tr class="bold"><td>Kembali</td><td style="text-align:right;">${_currency.format(trx.nominalKembali)}</td></tr>
  </table>
  <hr>
  <p>Terima kasih!</p>
</body>
</html>
''';

    final uri = Uri.dataFromString(html, mimeType: 'text/html', encoding: utf8);
    await launchUrl(uri);
  }

  // Membuka modal dialog rincian barang belanjaan pada suatu faktur
  void _tampilkanDetailTransaksi(Transaksi trx) async {
    final details = await DatabaseHelper.instance.getDetailTransaksi(trx.id!);
    if (!mounted) return;

    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Row(
            children: [
              const Icon(Icons.receipt_long, color: Color(0xFF1E3A8A)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  trx.nomorFaktur,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Info Metadata Transaksi
                Text(
                  'Waktu: ${_formatTanggal(trx.tanggalTransaksi)}',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
                Text(
                  'Kasir: ${trx.namaKasirOrDefault}',
                  style: const TextStyle(fontSize: 12),
                ),
                Text(
                  'Pelanggan: ${trx.namaPelanggan ?? "Pelanggan Umum"}',
                  style: const TextStyle(fontSize: 12),
                ),
                Text(
                  'Metode: ${trx.metodePembayaran}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const Divider(height: 20),

                // Rincian Daftar Barang
                const Text(
                  'Rincian Belanja:',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                const SizedBox(height: 8),
                ...details.map(
                  (d) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                d.namaProduk,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                '${_currency.format(d.hargaSatuan)} x ${d.jumlahQty}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.grey,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          _currency.format(d.subtotal),
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 20),

                // Ringkasan Pembayaran
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Total Tagihan:',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text(
                      _currency.format(trx.totalBelanja),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF1E3A8A),
                        fontSize: 15,
                      ),
                    ),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Nominal Bayar:',
                      style: TextStyle(fontSize: 12),
                    ),
                    Text(
                      _currency.format(trx.nominalBayar),
                      style: const TextStyle(fontSize: 12),
                    ),
                  ],
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Kembalian:', style: TextStyle(fontSize: 12)),
                    Text(
                      _currency.format(trx.nominalKembali),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.green.shade700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton.icon(
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('Struk Thermal'),
              onPressed: () {
                final sb =
                    StringBuffer()
                      ..writeln('SMARTKASIR POS - ${trx.nomorFaktur}')
                      ..writeln(
                        'Waktu: ${_formatTanggal(trx.tanggalTransaksi)}',
                      )
                      ..writeln('Kasir: ${trx.namaKasirOrDefault}')
                      ..writeln('Pelanggan: ${trx.namaPelanggan ?? "Umum"}')
                      ..writeln('--------------------------------');
                for (final d in details) {
                  sb.writeln(
                    '${d.namaProduk} (${d.jumlahQty}x) = ${_currency.format(d.subtotal)}',
                  );
                }
                sb
                  ..writeln('--------------------------------')
                  ..writeln('TOTAL: ${_currency.format(trx.totalBelanja)}')
                  ..writeln('Bayar: ${_currency.format(trx.nominalBayar)}')
                  ..writeln('Kembali: ${_currency.format(trx.nominalKembali)}');

                Clipboard.setData(ClipboardData(text: sb.toString()));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Teks struk thermal disalin ke clipboard!'),
                  ),
                );
              },
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.print_outlined, size: 16),
              label: const Text('Cetak / PDF'),
              onPressed: () => _cetakDetailFakturPdf(trx, details),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Tutup'),
            ),
          ],
        );
      },
    );
  }

  // Format string ISO 8601 ke tanggal manusiawi
  String _formatTanggal(String isoString) {
    try {
      final dt = DateTime.parse(isoString);
      return DateFormat('dd MMM yyyy, HH:mm').format(dt);
    } catch (_) {
      return isoString;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        title: const Text('Riwayat Penjualan & Laporan'),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.picture_as_pdf_outlined),
            tooltip: 'Ekspor Laporan PDF',
            onPressed: _eksporLaporanOmzetPdf,
          ),
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Segarkan Laporan',
            onPressed: _muatDataRiwayat,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => _muatDataRiwayat(),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. BANNER RINGKASAN OMZET HARI INI
              FutureBuilder<dynamic>(
                future: _omzetFuture,
                builder: (context, snapshot) {
                  final omzet = snapshot.data?['total_omzet'] ?? 0.0;
                  final totalTrx = snapshot.data?['total_transaksi'] ?? 0;
                  final totalItem = snapshot.data?['total_item_terjual'] ?? 0;

                  return Card(
                    elevation: 2,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    color: const Color(0xFF1E3A8A),
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'Omzet Penjualan Hari Ini',
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.15),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  DateFormat(
                                    'dd MMMM yyyy',
                                  ).format(DateTime.now()),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _currency.format(omzet),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 26,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const Divider(color: Colors.white24, height: 24),
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Total Transaksi',
                                      style: TextStyle(
                                        color: Colors.white70,
                                        fontSize: 11,
                                      ),
                                    ),
                                    Text(
                                      '$totalTrx Faktur',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Produk Terjual',
                                      style: TextStyle(
                                        color: Colors.white70,
                                        fontSize: 11,
                                      ),
                                    ),
                                    Text(
                                      '$totalItem Pcs',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              const SizedBox(height: 20),

              // 2. JUDUL DAFTAR TRANSAKSI
              const Text(
                'Daftar Faktur Transaksi',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF1E3A8A),
                ),
              ),
              const SizedBox(height: 10),

              // 3. DAFTAR KARTU FAKTUR DARI SQLITE
              FutureBuilder<List<Transaksi>>(
                future: _transaksiFuture,
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return const Center(
                      child: Padding(
                        padding: EdgeInsets.all(32),
                        child: CircularProgressIndicator(),
                      ),
                    );
                  }
                  if (snapshot.hasError) {
                    return Center(
                      child: Text('Terjadi kesalahan: ${snapshot.error}'),
                    );
                  }
                  final daftar = snapshot.data ?? [];
                  if (daftar.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 40),
                        child: Column(
                          children: [
                            Icon(
                              Icons.receipt_long_outlined,
                              size: 60,
                              color: Colors.grey.shade400,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Belum ada transaksi tercatat',
                              style: TextStyle(color: Colors.grey.shade600),
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  return ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: daftar.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final trx = daftar[index];
                      return Card(
                        elevation: 1,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        color: Colors.white,
                        child: ListTile(
                          onTap: () => _tampilkanDetailTransaksi(trx),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 8,
                          ),
                          leading: CircleAvatar(
                            backgroundColor: const Color(
                              0xFF1E3A8A,
                            ).withValues(alpha: 0.1),
                            child: const Icon(
                              Icons.point_of_sale,
                              color: Color(0xFF1E3A8A),
                            ),
                          ),
                          title: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                trx.nomorFaktur,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color:
                                      trx.metodePembayaran == 'TUNAI'
                                          ? Colors.green.shade50
                                          : Colors.blue.shade50,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  trx.metodePembayaran,
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color:
                                        trx.metodePembayaran == 'TUNAI'
                                            ? Colors.green.shade800
                                            : Colors.blue.shade800,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 4),
                              Text(
                                '${_formatTanggal(trx.tanggalTransaksi)} • ${trx.totalItem} Item',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.grey,
                                ),
                              ),
                              Text(
                                'Kasir: ${trx.namaKasirOrDefault} | Member: ${trx.namaPelanggan ?? "Umum"}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.black54,
                                ),
                              ),
                            ],
                          ),
                          trailing: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                _currency.format(trx.totalBelanja),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF1E3A8A),
                                  fontSize: 13,
                                ),
                              ),
                              const Text(
                                'Lihat Detail >',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: Colors.blue,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

extension on Transaksi {
  String get namaKasirOrDefault => namaKaryawan ?? 'Ahmad Kasir';
}
