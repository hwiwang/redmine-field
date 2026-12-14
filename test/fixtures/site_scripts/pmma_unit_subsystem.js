$(function() {
  // 1. Sub System No. 与 Description 完整映射字典（共 180 条）
  var subSystemMap = {
    "1200-U-01-01": "Plant Air System",
    "1200-U-02-01": "Instrument Air System",
    "1200-U-03-01": "Nitrogen System",
    "1200-U-04-01": "Steam System",
    "1200-U-05-01": "Steam Drain System",
    "1600-U-01-01": "Plant Water System",
    "1600-U-02-01": "Domestic Water System",
    "1600-U-03-01": "Cooling Water System",
    "1600-U-04-01": "Chilled Water System",
    "1800-U-01-01": "Demineralized Water System",
    "2400-U-01-01": "Mixed Gas System",
    "900-U-01-01": "Natural Gas System",
    "900-U-02-01": "Process Waste Water System",
    "900-U-02-02": "Initial Rainwater System",
    "900-U-02-03": "Sanitary Waste Water System",
    "900-U-02-04": "Laboratory Waste Water System",
    "500-U-01-01": "Fire Water Main System",
    "500-U-01-02": "Foam System",
    "100-BD-01-01": "Buildinging Civil Work",
    "100-BD-01-02": "Building HVAC Work",
    "100-BD-01-11": "Electrical equipment Work",
    "100-BD-01-12": "Grounding/Lightning Protection Work",
    "100-BD-01-13": "Lighting Work",
    "100-BD-01-14": "Telephone & Network Work",
    "100-BD-01-15": "Automatic Fire Alarm Work",
    "100-BD-01-16": "Access Control Work",
    "100-BD-01-17": "CCTV Work",
    "100-BD-01-21": "Building  FF Work",
    "100-BD-01-22": "Building plumbing Work",
    "100-BD-02-01": "Building Civil Work",
    "100-BD-02-02": "Building HVAC Work",
    "100-BD-02-11": "Electrical equipment Work",
    "100-BD-02-12": "Grounding/Lightning Protection Work",
    "100-BD-02-13": "Lighting Work",
    "100-BD-02-14": "Telephone & Network Work",
    "100-BD-02-15": "Page&party Work",
    "100-BD-02-16": "Automatic Fire Alarm Work",
    "100-BD-02-17": "Access Control Work",
    "100-BD-02-18": "CCTV Work",
    "100-BD-02-21": "Building  FF Work",
    "100-BD-02-22": "Building plumbing Work",
    "100-BD-02-31": "DCS/SIS system",
    "100-BD-02-32": "GDS  system",
    "100-BD-03-01": "Building Civil Work",
    "100-BD-03-02": "Building HVAC Work",
    "100-BD-03-11": "Electrical equipment Work",
    "100-BD-03-12": "Grounding/Lightning Protection Work",
    "100-BD-03-13": "Lighting Work",
    "100-BD-03-14": "Telephone & Network Work",
    "100-BD-03-16": "Automatic Fire Alarm Work",
    "100-BD-03-17": "Access Control Work",
    "100-BD-03-18": "CCTV Work",
    "100-BD-03-21": "Building  FF Work",
    "100-BD-03-22": "Building plumbing Work",
    "100-BD-03-41": "Lab decoration and analyse apparatus",
    "100-BD-04-01": "Building Civil Work",
    "100-BD-04-02": "Building HVAC Work",
    "100-BD-04-11": "Electrical equipment Work",
    "100-BD-04-12": "Grounding/Lightning Protection Work",
    "100-BD-04-13": "Lighting Work",
    "100-BD-04-16": "Automatic Fire Alarm Work",
    "100-BD-04-17": "Access Control Work",
    "100-BD-04-18": "CCTV Work",
    "100-BD-04-21": "Building  FF Work",
    "100-BD-04-22": "Building plumbing Work",
    "100-BD-05-01": "Building Civil Work",
    "100-BD-05-02": "Building HVAC Work",
    "100-BD-05-11": "Electrical equipment Work",
    "100-BD-05-12": "Grounding/Lightning Protection Work",
    "100-BD-05-13": "Lighting Work",
    "100-BD-05-14": "Telephone & Network Work",
    "100-BD-05-15": "Automatic Fire Alarm Work",
    "100-BD-05-16": "CCTV Work",
    "100-BD-05-21": "Building  FF Work",
    "100-BD-05-22": "Building plumbing Work",
    "500-BD-01-01": "Building Civil Work",
    "500-BD-01-02": "Building HVAC Work",
    "500-BD-01-11": "Electrical equipment Work",
    "500-BD-01-12": "Grounding/Lightning Protection Work",
    "500-BD-01-13": "Lighting Work",
    "500-BD-01-14": "Telephone & Network Work",
    "500-BD-01-15": "Automatic Fire Alarm Work",
    "500-BD-01-16": "CCTV Work",
    "500-BD-01-21": "Building  FF Work",
    "1200-BD-01-01": "Building Civil Work",
    "1200-BD-01-02": "Building HVAC Work",
    "1200-BD-01-11": "Electrical equipment Work",
    "1200-BD-01-12": "Grounding/Lightning Protection Work",
    "1200-BD-01-13": "Lighting Work",
    "1200-BD-01-14": "Telephone & Network Work",
    "1200-BD-01-15": "Automatic Fire Alarm Work",
    "1200-BD-01-16": "CCTV Work",
    "1200-BD-01-21": "Building  FF Work",
    "1300-BD-01-01": "Buildinging Civil Work",
    "1300-BD-01-02": "Building HVAC Work",
    "1300-BD-01-11": "Electrical equipment Work",
    "1300-BD-01-12": "Grounding/Lightning Protection Work",
    "1300-BD-01-13": "Lighting Work",
    "1300-BD-01-14": "Telephone & Network Work",
    "1300-BD-01-15": "Page&party Work",
    "1300-BD-01-16": "Automatic Fire Alarm Work",
    "1300-BD-01-17": "Access Control Work",
    "1300-BD-01-18": "CCTV Work",
    "1300-BD-01-21": "Building  FF Work",
    "1300-BD-01-22": "Building plumbing Work",
    "1800-BD-01-01": "Building Civil Work",
    "1800-BD-01-02": "Building HVAC Work",
    "1800-BD-01-11": "Electrical equipment Work",
    "1800-BD-01-12": "Grounding/Lightning Protection Work",
    "1800-BD-01-13": "Lighting Work",
    "1800-BD-01-14": "Automatic Fire Alarm Work",
    "1800-BD-01-21": "Building FF Work",
    "2000-BD-01-01": "Building Civil Work",
    "2000-BD-01-02": "Building HVAC Work",
    "2000-BD-01-11": "Electrical equipment Work",
    "2000-BD-01-12": "Grounding/Lightning Protection Work",
    "2000-BD-01-13": "Lighting Work",
    "2000-BD-01-14": "Automatic Fire Alarm Work",
    "2000-BD-01-15": "CCTV Work",
    "2000-BD-01-21": "Building  FF Work",
    "2000-BD-02-01": "Building Civil Work",
    "2000-BD-02-02": "Building HVAC Work",
    "2000-BD-02-11": "Electrical equipment Work",
    "2000-BD-02-12": "Grounding/Lightning Protection Work",
    "2000-BD-02-13": "Lighting Work",
    "2000-BD-02-14": "Automatic Fire Alarm Work",
    "2000-BD-02-15": "CCTV Work",
    "2000-BD-02-21": "Building  FF Work",
    "2000-BD-03-01": "Building Civil Work",
    "2000-BD-03-02": "Building HVAC Work",
    "2000-BD-03-11": "Electrical equipment Work",
    "2000-BD-03-12": "Grounding/Lightning Protection Work",
    "2000-BD-03-13": "Lighting Work",
    "2000-BD-03-14": "Automatic Fire Alarm Work",
    "2000-BD-03-15": "CCTV Work",
    "2000-BD-03-21": "Building  FF Work",
    "2300-BD-01-01": "Building Civil Work",
    "2300-BD-01-02": "Building HVAC Work",
    "2300-BD-01-11": "Electrical equipment Work",
    "2300-BD-01-12": "Grounding/Lightning Protection Work",
    "2300-BD-01-13": "Lighting Work",
    "2300-BD-01-14": "Automatic Fire Alarm Work",
    "2300-BD-01-15": "CCTV Work",
    "2300-BD-01-21": "Building  FF Work",
    "2500-BD-01-01": "Building Civil Work",
    "2500-BD-01-02": "Building HVAC Work",
    "2500-BD-01-11": "Electrical equipment Work",
    "2500-BD-01-12": "Grounding/Lightning Protection Work",
    "2500-BD-01-13": "Lighting Work",
    "2500-BD-01-14": "Automatic Fire Alarm Work",
    "2500-BD-01-15": "CCTV Work",
    "2500-BD-01-21": "Building  FF Work",
    "2500-BD-02-01": "Building Civil Work",
    "2500-BD-02-02": "Building HVAC Work",
    "2500-BD-02-11": "Electrical equipment Work",
    "2500-BD-02-12": "Grounding/Lightning Protection Work",
    "2500-BD-02-13": "Lighting Work",
    "2500-BD-02-14": "Telephone & Network Work",
    "2500-BD-02-15": "Automatic Fire Alarm Work",
    "2500-BD-02-16": "CCTV Work",
    "2500-BD-02-21": "Building  FF Work",
    "2500-BD-02-22": "Building plumbing Work",
    "0000-PP-01-01": "Overall  Paving",
    "0000-PP-02-01": "Road And Rainwater Drainage System",
    "0000-CV-01-01": "Overall Fence, gate and road，road lighting",
    "0000-CV-02-01": "Foundation",
    "0000-CV-02-02": "Pipe rack  Structure",
    "0000-EL-01-01": "Overall Area Lighting Work",
    "0000-EL-02-01": "Perimeter security/intrusion alarm system",
    "0000-EL-02-02": "Electronic petrol system",
    "0000-EL-03-01": "Page&party system",
    "0000-EL-03-02": "Fire alarm system",
    "0000-EL-03-03": "Telephone & Network Work system",
    "0000-EL-04-01": "Cathodic protection System",
    "0000-IN-01-01": "Gas Detection System",
    "0000-IN-02-01": "NMHC mornitoring devices at boundary",
    "0000-EQ-01-01": "Hoist, Crane",
    "0000-EQ-01-02": "Weight Bridge",
    "2400-P-01-01": "MMA  Feed System",
    "2400-P-02-01": "MA  Feed System",
    "2400-P-03-01": "Chain Transfer Agent  Feed System",
    "2400-P-04-01": "Toluene System",
    "2400-P-04-02": "Used Toluene System",
    "2400-P-05-01": "Monomer Recovered System",
    "2400-P-06-01": "Waste Liquid System",
    "1800-P-01-01": "Initiator System",
    "1800-P-02-01": "Make-up Monomer Mix System",
    "1800-P-03-01": "Polymerization System",
    "1800-P-04-01": "Extruder System",
    "1800-P-05-01": "Pelletizer System",
    "1800-P-05-02": "Pelletizing Wet Scrubber System",
    "1800-P-05-03": "Pelletizing Hot Water System",
    "1800-P-06-01": "Reliease Additives System",
    "1800-P-07-01": "Vacuum Pump System",
    "1800-P-08-01": "Waste Gas To RTO System",
    "1800-P-08-02": "Exhaust Air Vent To Others System",
    "1400-P-01-01": "RTO System",
    "1400-P-02-01": "Hot Oil Boiler System",
    "1400-P-03-01": "Hot Oil Circulation System",
    "2500-P-01-01": "Pneumatic Convering System",
    "2500-P-02-01": "Auto Packing Machine System",
    "2500-P-03-01": "Auto Bagging Loading System",
    "2500-P-04-01": "Injection Molding Machine System",
    "1900-P-01-01": "CR Process System"
  };

  // 缓存初始的 Sub System 全部选项
  var allSubSysOptions = null;

  function initCascade() {
    var $unit = $('#issue_custom_field_values_8');
    var $subSys = $('#issue_custom_field_values_9');
    var $subDesc = $('#issue_custom_field_values_11');

    if (!$unit.length || !$subSys.length) return;

    // 首次加载时备份所有原始 <option>
    if (!allSubSysOptions) {
      allSubSysOptions = $subSys.find('option').clone();
    }

    // 将 Sub System Description 设为只读并添加灰色提示底色，防止人工误改
    if ($subDesc.length) {
      $subDesc.prop('readonly', true).css({
        'background-color': '#f4f4f4',
        'color': '#555',
        'cursor': 'not-allowed'
      });
    }

    // 根据选中的 Unit 过滤 Sub System No. 下拉选项
    function filterSubSystems(keepCurrentValue) {
      var selectedUnit = $.trim($unit.val());
      var currentSubVal = keepCurrentValue ? $.trim($subSys.val()) : '';

      $subSys.empty();
      allSubSysOptions.each(function() {
        var optVal = $.trim($(this).val());
        // 保留空白默认选项，或前缀匹配 "Unit-" 的选项
        if (optVal === '' || (selectedUnit !== '' && optVal.indexOf(selectedUnit + '-') === 0)) {
          $subSys.append($(this).clone());
        }
      });

      // 恢复或清空选中值，并同步更新 Description
      if (currentSubVal && $subSys.find('option[value="' + currentSubVal + '"]').length > 0) {
        $subSys.val(currentSubVal);
      } else {
        $subSys.val('');
      }
      updateDescription();
    }

    // 根据选中的 Sub System No. 自动填充 Description
    function updateDescription() {
      if (!$subDesc.length) return;
      var subVal = $.trim($subSys.val());
      var desc = subSystemMap[subVal] || '';
      $subDesc.val(desc);
    }

    // 绑定事件（使用命名空间防止重复绑定）
    $unit.off('change.unitCascade').on('change.unitCascade', function() {
      filterSubSystems(false);
    });

    $subSys.off('change.subSysDesc').on('change.subSysDesc', function() {
      updateDescription();
    });

    // 页面初始化或编辑现有 Issue 时，保留原有值并立即过滤/填充
    filterSubSystems(true);
  }

  // 页面加载完成时执行
  initCascade();

  // 兼容 Redmine 切换跟踪标签(Tracker)或状态时的局部 AJAX 表单刷新
  $(document).ajaxComplete(function(event, xhr, settings) {
    if (settings.url && settings.url.indexOf('issues') !== -1) {
      allSubSysOptions = null;
      initCascade();
    }
  });
});
