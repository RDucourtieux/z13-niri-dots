import QtQuick
import QtQuick.Layouts
import Quickshell
import "../lib" as Lib
import "../calendar/MonthGrid.js" as Cal

// maxEvents controlled via Lib.Configuration.maxEvents

Lib.Card {
  id: root
  signal closeRequested()
  property bool active: true
  
  // Fetch upcoming events (including currently happening)
  Lib.CommandPoll {
    id: calEvent
    running: root.active
    interval: 60000
    // read-only events (holidays, others' calendars, invitations) get a lock
    command: ["python3", Qt.resolvedUrl("../utils/calendar_helper.py").toString().replace(/^file:\/\//, ""), "upcoming", "30"]
    parse: function(out) {
      var events = []
      try { events = JSON.parse(String(out)) } catch (e) { return [] }
      if (!Array.isArray(events)) return []
      return Cal.dashboardRows(events, Date.now(), Lib.Configuration.maxEvents || 1)
    }
  }

  property bool hasEvents: calEvent.value && calEvent.value.length > 0
  
  Layout.preferredHeight: hasEvents ? implicitHeight : 0
  visible: hasEvents
  clip: true
  

  ColumnLayout {
    id: content
    anchors.fill: parent
    spacing: 8
    
    
    // Header: "Upcoming"
    Text {
      text: "Upcoming"
      font.family: theme.textFont
      font.pixelSize: 13
      font.weight: 700
      color: (root.theme ? root.theme.textPrimary : "#d3c6aa")
    }
    
    // Events list
    ColumnLayout {
      Layout.fillWidth: true
      spacing: 8
      
      Repeater {
        model: calEvent.value
        
        ColumnLayout {
          Layout.fillWidth: true
          spacing: 8
          
          RowLayout {
            Layout.fillWidth: true
            spacing: 10
            
            // Day indicator 
            Text {
              text: modelData.day
              font.family: theme.textFont
              font.pixelSize: 14
              font.weight: 600
              color: (root.theme ? root.theme.accent : theme.accent)
              Layout.alignment: Qt.AlignVCenter
            }
            
            // Event details - single row
            RowLayout {
              Layout.fillWidth: true
              spacing: 8
              
              Text {
                visible: modelData.locked === true
                text: "\uf023"
                font.family: theme.iconFont
                font.pixelSize: 11
                color: (root.theme ? root.theme.textSecondary : theme.fgMuted)
              }

              Text {
                text: modelData.title
                font.family: theme.textFont
                font.pixelSize: 14
                font.weight: 600
                color: (root.theme ? root.theme.textPrimary : theme.fgMain)
                elide: Text.ElideRight
                Layout.fillWidth: true
              }
              
              Text {
                text: {
                  var result = ""
                  var timeStr = modelData.time
                  if (timeStr.indexOf("-") !== -1) {
                    var times = timeStr.split("-")
                    result = times[0].trim() + " - " + times[1].trim()
                  } else {
                    result = timeStr
                  }
                  if (modelData.location && modelData.location !== "") {
                    var loc = modelData.location
                    if (loc.length > 13) {
                      loc = loc.substring(0, 13)
                    }
                    result += " • " + loc
                  }
                  return result
                }
                font.family: theme.textFont
                font.pixelSize: 12
                font.weight: 400
                color: (root.theme ? root.theme.textSecondary : theme.fgMuted)
                opacity: 0.7
                elide: Text.ElideRight
              }
            }
          }
          /*
          // Divider (between events)
          Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 1
            Layout.topMargin: 4
            color: (root.theme ? root.theme.border : "#40ffffff")
            opacity: 0.3
            visible: index < calEvent.value.length - 1
          }
          */
        }
      }
    }
  }
  
  // Click to open calendar
  MouseArea {
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    onClicked: {
      Lib.Shell.calendarRequested()
      root.closeRequested()
    }
  }
}
